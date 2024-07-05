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
    prompt = params[:prompt] || "Give me fishing tips for beginners."
    openai_service = AzureService.new
    @chat = current_user.chats.find(params[:chat_id])
    @question = @chat.messages.create!(role: 'user', content: prompt)
    answer = openai_service.generate_text(prompt)
    @response = @chat.messages.create!(role: 'assistant', content: answer)

    respond_to do |format|
     format.turbo_stream
    end
  end
end
