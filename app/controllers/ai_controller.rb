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

  skip_before_action :authenticate_user!, only: %i[chat_index chat_completions]
  after_action :log_ai_usage, only: %i[chat_completions find_bait_shops]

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

  def find_bait_shops
    check_ai_usage
    @spot = current_user.spots.find(params[:spot_id])
    openai_service = AzureService.new
    if @spot.update(strategy: openai_service.generate_text(prompt(openai_service, @spot.lat, @spot.long)))
      respond_to do |format|
        format.turbo_stream { flash.now[:notice] = 'Spot was successfully updated.' }
      end
    else
      @spot.update(strategy: 'Oops! Something went wrong.')
      respond_to do |format|
        format.turbo_stream { flash.now[:error] = 'Something went wrong.' }
      end
    end
  rescue AiUsageError => e
    @spot = current_user.spots.find(params[:spot_id])
    respond_to do |format|
      format.turbo_stream { flash.now[:error] = "Something went wrong. #{e.message}" }
    end
  end

  private

  def user_chat_completions
    check_ai_usage
    @chat = current_user.chats.find(params[:chat_id])

    handle_chat_completions(trim_to_150_words(untrimmed_prompt))

    respond_to(&:turbo_stream)
  rescue AiUsageError
    @chat = current_user.chats.find(params[:chat_id])
    @question = @chat.messages.create!(role: 'user', content: untrimmed_prompt)
    @response = @chat.messages.create!(role: 'assistant', content: 'You have exceeded your AI usage limit for today.')
  end

  def guest_chat_completions
    if guest_prompts_left < 1
      @signup_wall = true
    else
      prompt = trim_to_150_words(untrimmed_prompt)
      @question = Message.new(role: 'user', content: prompt)
      @response = Message.new(role: 'assistant', content: guest_answer(prompt))
    end
    # log_ai_usage runs after render, so subtract the prompt being served now
    @guest_prompts_left = @signup_wall ? 0 : guest_prompts_left - 1
    respond_to(&:turbo_stream)
  end

  def guest_answer(prompt)
    AzureService.new.generate_text(prompt)
  rescue StandardError => e
    Rails.logger.error "Error in guest chat_completions: #{e.message}"
    'Skipper is busy helping another angler right now — please try again in a moment.'
  end

  def guest_prompts_left
    used = ThrottleLog.where(ip: request.remote_ip, path: request.path, request_method: 'POST')
                      .where('timestamp >= ?', 1.day.ago).count
    [GUEST_PROMPT_LIMIT - used, 0].max
  end

  def untrimmed_prompt
    params[:prompt].presence || 'Give me fishing tips for beginners.'
  end

  # Only invoked for signed-in flows, so current_user is always present here.
  def check_ai_usage
    raise AiUsageError, 'Skipper is at capacity right now — please try again later.' if global_prompts_used >= GLOBAL_DAILY_PROMPT_LIMIT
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
    return if @signup_wall

    ThrottleLog.create(
      ip: request.remote_ip,
      user_id: current_user&.id,
      path: request.path,
      request_method: request.method,
      timestamp: Time.current
    )
  end

  def prompt(service, lat, long)
    r = service.lat_long_to_address(lat, long)
    address = r[:address]
    if address
      "You are an expert travel agent specializing in fishing trips. My current location is #{address}. Please find a bait shop within 25 miles from that location. Respond with one bait shop and be concise responding in 60 words or less. Add html tags to highlight the shop name and location. If a bait shop cannot be found respond with 'bait shop not found within 25 miles'."
    else
      "You are an expert travel agent specializing in fishing trips. My current location is latitude: #{lat}, longitude: #{long}. Please find a bait shop within 25 miles from that location. Respond with one bait shop and be concise responding in 60 words or less. If a bait shop cannot be found respond with 'bait shop not found within 25 miles'."
    end
  end

  def handle_chat_completions(prompt)
    ActiveRecord::Base.transaction do
      create_user_message(prompt)
      answer = generate_answer
      create_assistant_message(answer)
    end
  rescue StandardError => e
    log_error(e.message)
    create_error_messages(prompt)
  end

  def create_user_message(prompt)
    @question = @chat.messages.create!(role: 'user', content: prompt)
  end

  # Sends the recent conversation (including the just-created user message) so
  # Skipper has context for follow-ups. AzureService prepends the system prompt.
  def generate_answer
    AzureService.new.generate_text(conversation_history)
  end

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

  def log_error(message)
    Rails.logger.error "Error in chat_completions: #{message}"
    @logger = @chat.messages.create!(role: 'logger', content: "Error in chat_completions: #{message}")
  end

  def create_error_messages(prompt)
    @question = @chat.messages.create!(role: 'user', content: prompt)
    @response = @chat.messages.create!(role: 'assistant', content: 'Skipper hit a snag answering that one — please try again.')
  end

  def trim_to_150_words(text)
    words = text.split
    words[0...150].join(' ')
  end
end
