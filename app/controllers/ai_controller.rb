# frozen_string_literal: true

class AiController < ApplicationController
  before_action :authenticate_user!
  before_action :ensure_eula!

  def chat_index
    @chat = current_user.chats&.last
    return @chat if @chat.present?

    @chat = current_user.chats.create
    @chat.messages.create!(role: 'system', content: ::AzureService::GROUNDING_PROMPT)
    @chat
  end

  def chat_completions
    untrimmed_prompt = params[:prompt].presence || 'Give me fishing tips for beginners.'
    @chat = current_user.chats.find(params[:chat_id])

    handle_chat_completions(trim_to_150_words(untrimmed_prompt))

    respond_to(&:turbo_stream)
  end

  private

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
