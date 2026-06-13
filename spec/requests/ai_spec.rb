# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'AI fishing guide', type: :request do
  # respond_to(&:turbo_stream) raises UnknownFormat unless the request accepts it.
  let(:turbo_headers) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }

  before do
    azure = instance_double(AzureService,
                            generate_text: 'Reds bite at dawn near the mangroves.',
                            lat_long_to_address: { address: '123 Test Rd' })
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

  describe 'find bait shops' do
    let(:user) { create(:user) }
    let(:spot) { create(:spot, users: [user]) }

    before { sign_in user }

    it 'updates the spot strategy with the AI response' do
      post ai_bait_shops_path, params: { spot_id: spot.id }, headers: turbo_headers

      expect(response).to have_http_status(:ok)
      expect(spot.reload.strategy).to eq('Reds bite at dawn near the mangroves.')
    end
  end
end
