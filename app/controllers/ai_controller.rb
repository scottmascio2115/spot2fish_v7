# frozen_string_literal: true

class AiController < ApplicationController
  before_action :authenticate_user!
  before_action :ensure_eula!
  after_action :log_ai_usage, only: %i[chat_completions find_bait_shops]

  def chat_index
    @chat = current_user.chats&.last
    return @chat if @chat.present?

    @chat = current_user.chats.create
    @chat.messages.create!(role: 'system', content: ::AzureService::GROUNDING_PROMPT)
    @chat
  end

  def chat_completions
    check_ai_usage
    untrimmed_prompt = params[:prompt].presence || 'Give me fishing tips for beginners.'
    @chat = current_user.chats.find(params[:chat_id])

    handle_chat_completions(trim_to_150_words(untrimmed_prompt))

    respond_to(&:turbo_stream)
  rescue AiUsageError
    @chat = current_user.chats.find(params[:chat_id])
    @question = @chat.messages.create!(role: 'user',
                                       content: params[:prompt].presence || 'Give me fishing tips for beginners.')
    @response = @chat.messages.create!(role: 'assistant', content: 'You have exceeded your AI usage limit for today.')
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

  def check_ai_usage
    if ThrottleLog.where(ip: request.remote_ip, path: request.path, request_method: request.method).where(
      'timestamp >= ?', 1.day.ago
    ).count > 10
      raise AiUsageError, 'You have exceeded your AI usage limit for today.'
    end
  end

  def log_ai_usage
    ThrottleLog.create(
      ip: request.remote_ip,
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
      answer = generate_answer(prompt)
      create_assistant_message(answer)
    end
  rescue StandardError => e
    log_error(e.message)
    create_error_messages(prompt)
  end

  def create_user_message(prompt)
    @question = @chat.messages.create!(role: 'user', content: prompt)
  end

  def generate_answer(prompt)
    openai_service = AzureService.new
    openai_service.generate_text(prompt)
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
    @response = @chat.messages.create!(role: 'assistant', content: 'Oops! Something went wrong.')
  end

  def trim_to_150_words(text)
    words = text.split
    words[0...150].join(' ')
  end
end
