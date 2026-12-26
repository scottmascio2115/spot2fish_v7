# frozen_string_literal: true

class AiController < ApplicationController
  # Guests may try Skipper without an account: GUEST_PROMPT_LIMIT prompts
  # per IP per day (tracked via ThrottleLog), then a signup wall.
  GUEST_PROMPT_LIMIT = 3
  USER_PROMPT_LIMIT = 10
  # App-wide ceiling across all users/IPs in a rolling 24h window. A backstop
  # against distributed abuse that per-user limits can't catch. The hard cap on
  # spend still lives in Azure (budget + deployment quota) — see
  # docs/azure_cost_controls.md.
  GLOBAL_DAILY_PROMPT_LIMIT = 1_000
  # Number of recent user/assistant messages sent to Azure as context so Skipper
  # can follow up coherently while keeping token usage (and cost) bounded.
  MAX_HISTORY_MESSAGES = 6
  BUSY_ANSWER = 'Skipper is busy helping another angler right now — please try again in a moment.'

  skip_before_action :authenticate_user!, only: %i[chat_index chat_completions]
  # The answer is only ever rendered as a Turbo Stream. Refuse anything else
  # before a prompt is sent: a request for another format used to reach Azure
  # and then fail to render, which skipped the usage log below, so it was
  # never counted against the guest, per-user or global cap.
  before_action :require_turbo_stream, only: %i[chat_completions]
  # `ensure`, not an after_action: a prompt that reached Azure is counted even
  # when something after the call raises.
  around_action :record_ai_usage, only: %i[chat_completions]

  def chat_index
    return @guest_prompts_left = guest_prompts_left unless user_signed_in?

    @chat = current_user.chats&.last
    return @chat if @chat.present?

    @chat = current_user.chats.create
    @chat.messages.create!(role: 'system', content: ::AzureService::GROUNDING_PROMPT)
    @chat
  end

  def chat_completions
    user_signed_in? ? user_chat_completions : guest_chat_completions
  end

  private

  def require_turbo_stream
    head :not_acceptable unless request.format.turbo_stream?
  end

  def record_ai_usage
    yield
  ensure
    log_ai_usage
  end

  def user_chat_completions
    check_ai_usage
    @chat = current_user.chats.find(params[:chat_id])

    handle_chat_completions(trim_to_150_words(untrimmed_prompt))

    respond_to(&:turbo_stream)
  rescue AiUsageError
    # Refused before any Azure call — see log_ai_usage.
    @usage_refused = true
    @chat = current_user.chats.find(params[:chat_id])
    @question = @chat.messages.create!(role: 'user', content: trim_to_150_words(untrimmed_prompt))
    @response = @chat.messages.create!(role: 'assistant', content: 'You have exceeded your AI usage limit for today.')
  end

  def guest_chat_completions
    @guest_prompts_left = guest_prompts_left
    serve_guest_answer unless block_guest_request
    respond_to(&:turbo_stream)
  end

  # Sets the flag for why a guest request is turned away before reaching Azure
  # (returns truthy), or nil when the request may proceed. The global-capacity
  # check is the backstop against distributed guest floods that per-IP limits
  # can't catch — and that the signed-in `check_ai_usage` path never sees.
  def block_guest_request
    if @guest_prompts_left < 1
      @guest_prompts_left = 0
      @signup_wall = true
    elsif global_prompts_used >= GLOBAL_DAILY_PROMPT_LIMIT
      @at_capacity = true
    elsif !verify_turnstile
      @turnstile_failed = true
    end
  end

  def serve_guest_answer
    prompt = trim_to_150_words(untrimmed_prompt)
    @question = Message.new(role: 'user', content: prompt)
    @response = Message.new(role: 'assistant', content: guest_answer(prompt))
    @served = true
    # log_ai_usage runs after render, so subtract the prompt being served now
    # (one refused for want of a slot is free).
    @guest_prompts_left -= 1 if @prompt_sent
  end

  def verify_turnstile
    TurnstileVerifier.verify(params['cf-turnstile-response'], remoteip: request.remote_ip)
  end

  def guest_answer(prompt)
    ask_azure(prompt)
  rescue SkipperSlots::Busy
    BUSY_ANSWER
  rescue StandardError => e
    Rails.logger.error "Error in guest chat_completions: #{e.message}"
    note_answer_failure(e)
    BUSY_ANSWER
  end

  # The only way to Azure from here. Raises SkipperSlots::Busy, with nothing
  # sent, when too many questions are already waiting for an answer.
  def ask_azure(input)
    SkipperSlots.hold do
      @prompt_sent = true
      AzureService.new.generate_text(input)
    end
  end

  # Counted per IP across every spelling of the endpoint's URL. Matching on
  # the request path gave `/ai/fishing_guide.turbo_stream` and a trailing
  # slash a fresh allowance each; only this action writes ThrottleLog rows.
  def guest_prompts_left
    used = ThrottleLog.where(ip: request.remote_ip, request_method: 'POST')
                      .where('timestamp >= ?', 1.day.ago).count
    [GUEST_PROMPT_LIMIT - used, 0].max
  end

  def untrimmed_prompt
    params[:prompt].presence || 'Give me fishing tips for beginners.'
  end

  # Only invoked for signed-in flows, so current_user is always present here.
  def check_ai_usage
    if global_prompts_used >= GLOBAL_DAILY_PROMPT_LIMIT
      raise AiUsageError,
            'Skipper is at capacity right now — please try again later.'
    end
    raise AiUsageError, 'You have exceeded your AI usage limit for today.' if user_prompts_used >= USER_PROMPT_LIMIT
  end

  def user_prompts_used
    ThrottleLog.where(user_id: current_user.id)
               .where('timestamp >= ?', 1.day.ago).count
  end

  def global_prompts_used
    ThrottleLog.where('timestamp >= ?', 1.day.ago).count
  end

  def log_ai_usage
    # Don't bill a prompt against the limits when we never called Azure: guest
    # request blocked by the signup wall, global capacity, or failed Turnstile,
    # or a signed-in request refused by the per-user or global limit. Counting
    # a refusal would extend the user's own rolling lockout and eat into the
    # global cap for everyone, for a prompt Skipper never saw.
    # @prompt_sent is set immediately before each Azure call, so a request that
    # failed earlier for any other reason (unknown chat id) is not billed.
    return if @signup_wall || @at_capacity || @turnstile_failed || @usage_refused
    return unless @prompt_sent

    ThrottleLog.create(
      ip: request.remote_ip,
      user_id: current_user&.id,
      path: ai_fishing_guide_path,
      request_method: request.method,
      timestamp: Time.current
    )
  end

  def handle_chat_completions(prompt)
    ActiveRecord::Base.transaction do
      create_user_message(prompt)
      answer = generate_answer
      create_assistant_message(answer)
    end
  rescue SkipperSlots::Busy
    create_fallback_messages(prompt, BUSY_ANSWER)
  rescue StandardError => e
    log_failed_answer(e)
    create_fallback_messages(prompt, 'Skipper hit a snag answering that one — please try again.')
  end

  # An answer that failed is shown as a friendly fallback, so nobody sees the
  # failure unless it is counted (the admin AI usage page) and reported. The
  # error carries Azure's status or a network error, never the prompt.
  def note_answer_failure(error)
    SkipperDailyReport.record_answer_error
    Sentry.capture_exception(error, level: :warning, tags: { source: 'skipper' })
  end

  def create_user_message(prompt)
    @question = @chat.messages.create!(role: 'user', content: prompt)
  end

  # Sends the recent conversation (including the just-created user message) so
  # Skipper has context for follow-ups. AzureService prepends the system prompt.
  def generate_answer = ask_azure(conversation_history)

  def conversation_history
    @chat.messages
         .where(role: %w[user assistant])
         .order(:created_at)
         .last(MAX_HISTORY_MESSAGES)
         .map { |m| { role: m.role, content: m.content } }
  end

  def create_assistant_message(answer)
    @response = @chat.messages.create!(role: 'assistant', content: answer)
  end

  def log_failed_answer(error)
    note_answer_failure(error)
    message = error.message
    Rails.logger.error "Error in chat_completions: #{message}"
    @logger = @chat.messages.create!(role: 'logger', content: "Error in chat_completions: #{message}")
  end

  def create_fallback_messages(prompt, answer)
    create_user_message(prompt)
    create_assistant_message(answer)
  end

  def trim_to_150_words(text)
    words = text.split
    words[0...150].join(' ')
  end
end
