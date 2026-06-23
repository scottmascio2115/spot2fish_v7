# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'AI fishing guide', type: :request do
  # respond_to(&:turbo_stream) raises UnknownFormat unless the request accepts it.
  let(:turbo_headers) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }

  before do
    azure = instance_double(AzureService,
                            generate_text: 'Reds bite at dawn near the mangroves.')
    allow(AzureService).to receive(:new).and_return(azure)
  end

  describe 'guest chat' do
    it 'answers a guest question' do
      post ai_fishing_guide_path, params: { prompt: 'where are the reds?' }, headers: turbo_headers

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Reds bite at dawn')
    end

    it 'shows the signup wall after the free quota is used' do
      create_list(:throttle_log, AiController::GUEST_PROMPT_LIMIT,
                  ip: '127.0.0.1', path: '/ai/fishing_guide', request_method: 'POST', timestamp: 1.hour.ago)

      post ai_fishing_guide_path, params: { prompt: 'one more?' }, headers: turbo_headers

      expect(response.body).to include('free questions for today')
    end

    it 'shows an at-capacity notice (no Azure call) once the global limit is hit' do
      allow_any_instance_of(AiController).to receive(:global_prompts_used)
        .and_return(AiController::GLOBAL_DAILY_PROMPT_LIMIT)

      expect(AzureService).not_to receive(:new)
      expect do
        post ai_fishing_guide_path, params: { prompt: 'busy?' }, headers: turbo_headers
      end.not_to change(ThrottleLog, :count)

      expect(response.body).to include('swamped')
    end

    it 'rejects the request (no Azure call, no usage logged) when Turnstile fails' do
      allow(TurnstileVerifier).to receive(:verify).and_return(false)

      expect(AzureService).not_to receive(:new)
      expect do
        post ai_fishing_guide_path, params: { prompt: 'bot here' }, headers: turbo_headers
      end.not_to change(ThrottleLog, :count)

      expect(response.body).to include('verify').and include('human')
    end
  end

  describe 'signed-in chat' do
    let(:user) { create(:user) }
    let(:chat) { user.chats.create }

    before { sign_in user }

    it 'persists the conversation' do
      expect do
        post ai_fishing_guide_path, params: { prompt: 'tips please', chat_id: chat.id }, headers: turbo_headers
      end.to change { chat.messages.where(role: 'assistant').count }.by(1)

      expect(response).to have_http_status(:ok)
    end

    it 'blocks once the daily user limit is reached' do
      create_list(:throttle_log, AiController::USER_PROMPT_LIMIT, user_id: user.id, timestamp: 1.hour.ago)

      post ai_fishing_guide_path, params: { prompt: 'too many', chat_id: chat.id }, headers: turbo_headers

      expect(response.body).to include('exceeded your AI usage limit')
    end
  end
end
