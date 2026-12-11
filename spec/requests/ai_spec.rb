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

  # A prompt is counted against the daily limits only when it reached Azure.
  # Refusals (per-user limit, global cap) must not extend the lockout or use up
  # the shared cap; the limits themselves are unchanged.
  describe 'usage accounting for refused prompts' do
    include ActiveSupport::Testing::TimeHelpers

    let(:user) { create(:user) }
    let(:chat) { user.chats.create }

    def ask(prompt = 'one more?')
      post ai_fishing_guide_path, params: { prompt: prompt, chat_id: chat.id }, headers: turbo_headers
    end

    context 'when signed in and over the per-user limit' do
      before do
        sign_in user
        create_list(:throttle_log, AiController::USER_PROMPT_LIMIT, user_id: user.id, timestamp: 23.hours.ago)
      end

      it 'refuses without calling Azure or logging usage' do
        expect { ask }.not_to change(ThrottleLog, :count)

        expect(AzureService).not_to have_received(:new)
        expect(response.body).to include('exceeded your AI usage limit')
      end

      it 'keeps refusing on every retry' do
        3.times { ask }

        expect(AzureService).not_to have_received(:new)
        expect(ThrottleLog.where(user_id: user.id).count).to eq(AiController::USER_PROMPT_LIMIT)
      end

      it 'lets the user back in once their served prompts age out, however often they retried' do
        3.times { ask }

        travel_to(2.hours.from_now) do
          expect { ask('back again') }.to change(ThrottleLog, :count).by(1)
          expect(response.body).to include('Reds bite at dawn')
        end
      end
    end

    context 'when signed in and the global cap is reached' do
      before do
        sign_in user
        create_list(:throttle_log, AiController::GLOBAL_DAILY_PROMPT_LIMIT, timestamp: 1.hour.ago)
      end

      it 'refuses without calling Azure or logging usage' do
        expect { ask }.not_to change(ThrottleLog, :count)

        expect(AzureService).not_to have_received(:new)
      end
    end

    context 'when signed in and under the limits' do
      before { sign_in user }

      it 'still counts a served prompt' do
        expect { ask }.to change(ThrottleLog.where(user_id: user.id), :count).by(1)
      end

      it 'still counts a prompt that reached Azure and failed' do
        failing = instance_double(AzureService)
        allow(failing).to receive(:generate_text).and_raise(AzureService::AzureServiceError, 'boom')
        allow(AzureService).to receive(:new).and_return(failing)

        expect { ask }.to change(ThrottleLog.where(user_id: user.id), :count).by(1)
      end

      it 'enforces the per-user limit at exactly USER_PROMPT_LIMIT served prompts' do
        (AiController::USER_PROMPT_LIMIT + 2).times { ask }

        expect(ThrottleLog.where(user_id: user.id).count).to eq(AiController::USER_PROMPT_LIMIT)
        expect(response.body).to include('exceeded your AI usage limit')
      end
    end

    context 'when a guest' do
      it 'counts a served prompt and stops at GUEST_PROMPT_LIMIT, retries included' do
        (AiController::GUEST_PROMPT_LIMIT + 2).times do
          post ai_fishing_guide_path, params: { prompt: 'hi' }, headers: turbo_headers
        end

        expect(ThrottleLog.where(user_id: nil).count).to eq(AiController::GUEST_PROMPT_LIMIT)
        expect(response.body).to include('free questions for today')
      end
    end
  end
end
