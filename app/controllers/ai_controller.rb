# frozen_string_literal: true

class AiController < ApplicationController
  before_action :authenticate_user!

  ## index
  def chat_index
    @chat = current_user.chats.includes(:messages)&.last
    if @chat.present? && @chat.messages.size > 1
      @chat
    elsif @chat.present? && @chat.messages.size <= 1
      @chat
    else
      @chat = current_user.chats.create
      @chat.messages.create!(role: 'system', content: ::AzureService::GROUNDING_PROMPT)
    end
  end

  ## post
  def chat_completions
    prompt = params[:prompt].presence || 'Give me fishing tips for beginners.'
    @chat = current_user.chats.find(params[:chat_id])

    begin
      ActiveRecord::Base.transaction do
        @question = @chat.messages.create!(role: 'user', content: prompt)
        openai_service = AzureService.new
        answer = openai_service.generate_text(prompt)
        @response = @chat.messages.create!(role: 'assistant', content: answer)
      end
    rescue StandardError => e
      Rails.logger.error "Error in chat_completions: #{e.message}"
      @logger = @chat.messages.create!(role: 'logger', content: "Error in chat_completions: #{e.message}")
      @question = @chat.messages.create!(role: 'user', content: prompt)
      @response = @chat.messages.create!(role: 'assistant', content: 'Oops! Something went wrong.')
    end

    respond_to do |format|
      format.turbo_stream
    end
  end
end
