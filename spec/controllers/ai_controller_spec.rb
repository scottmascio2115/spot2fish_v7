# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AiController, type: :controller do
  let!(:user) { create(:user) }
  let!(:chat) { create(:chat, user:) }
  let(:message) { create(:message, chat: chat, role: 'system', content: 'System message') }

  before do
    sign_in user
    allow(controller).to receive(:authenticate_user!).and_return(true)
    allow(controller).to receive(:ensure_eula!).and_return(true)
  end

  describe 'GET #chat_index' do
    context 'when the user has a chat with more than one message' do
      let!(:second_message) { create(:message, chat:) }

      it 'assigns the last chat to @chat' do
        get :chat_index
        expect(assigns(:chat)).to eq(chat)
      end
    end

    context 'when the user has a chat with one or fewer messages' do
      it 'assigns the last chat to @chat' do
        get :chat_index
        expect(assigns(:chat)).to eq(chat)
      end
    end

    context 'when the user has no chat' do
      before do
        chat.destroy
      end

      it 'creates a new chat with a system message' do
        get :chat_index
        new_chat = user.chats.last
        expect(assigns(:chat)).to eq(new_chat)
        expect(new_chat.messages.first.role).to eq('system')
        expect(new_chat.messages.first.content).to eq(AzureService::GROUNDING_PROMPT)
      end
    end
  end

  describe 'POST #chat_completions' do
    let(:params) { { chat_id: chat.id, prompt: 'Give me fishing tips for beginners.' } }
    let(:mock_azure_service) do
      instance_double(AzureService, generate_text: 'Here are some fishing tips for beginners.')
    end

    before do
      allow(AzureService).to receive(:new).and_return(mock_azure_service)
    end

    context 'when the request is successful' do
      it 'creates a user message and an assistant message' do
        post :chat_completions, params:, format: :turbo_stream
        chat.reload
        expect(chat.messages.last(2).map(&:role)).to eq(%w[user assistant])
      end

      it 'logs usage with the signed-in user_id' do
        expect do
          post :chat_completions, params:, format: :turbo_stream
        end.to change(ThrottleLog, :count).by(1)
        expect(ThrottleLog.last.user_id).to eq(user.id)
      end
    end

    context 'with a prompt exceeding 150 words' do
      let(:long_prompt) { 'word ' * 200 } # 200 words long

      it 'trims the prompt to 150 words' do
        post :chat_completions, params: { chat_id: chat.id, prompt: long_prompt }, format: :turbo_stream

        chat.reload
        expect(chat.messages.where(role: 'user').last.content.split.size).to eq(150)
      end
    end

    context 'with a prompt within 150 words' do
      let(:prompt) { 'Give me fishing tips for beginners.' }

      it 'does not trim the prompt' do
        post :chat_completions, params: { chat_id: chat.id, prompt: }, format: :turbo_stream

        chat.reload
        expect(chat.messages.where(role: 'user').last.content).to eq(prompt)
      end
    end

    context 'conversation history' do
      it 'sends the recent user/assistant messages (with the new prompt) to Azure' do
        create(:message, chat:, role: 'user', content: 'Best lure for bass?')
        create(:message, chat:, role: 'assistant', content: 'A spinnerbait.')

        post :chat_completions, params:, format: :turbo_stream

        expect(mock_azure_service).to have_received(:generate_text) do |history|
          expect(history).to all(include(role: be_in(%w[user assistant])))
          expect(history.last).to eq(role: 'user', content: 'Give me fishing tips for beginners.')
          expect(history.map { |m| m[:content] }).to include('Best lure for bass?', 'A spinnerbait.')
        end
      end

      it 'caps history to MAX_HISTORY_MESSAGES and excludes system/logger rows' do
        10.times { |i| create(:message, chat:, role: 'user', content: "q#{i}") }

        post :chat_completions, params:, format: :turbo_stream

        expect(mock_azure_service).to have_received(:generate_text) do |history|
          expect(history.size).to eq(AiController::MAX_HISTORY_MESSAGES)
          expect(history.map { |m| m[:role] }).not_to include('system', 'logger')
        end
      end
    end

    context 'when an error occurs' do
      before do
        allow(mock_azure_service).to receive(:generate_text).and_raise(StandardError, 'Something went wrong')
      end

      it 'creates a logger message and an assistant error message' do
        post :chat_completions, params:, format: :turbo_stream
        chat.reload
        expect(chat.messages.last(3).map(&:role)).to eq(%w[logger user assistant])
        expect(chat.messages.last.content).to eq('Skipper hit a snag answering that one — please try again.')
      end
    end
  end

  describe 'GET #chat_index' do
    context 'when the user has existing chats' do
      it 'returns the last chat' do
        chat # Ensure the chat is created
        get :chat_index
        expect(assigns(:chat)).to eq(chat)
      end
    end

    context 'when the user has no chats' do
      before do
        user.chats.destroy_all
      end

      it 'creates a new chat with a system message' do
        expect do
          get :chat_index
        end.to change { user.chats.count }.by(1)
        expect(assigns(:chat).messages.first.role).to eq('system')
      end
    end
  end

  describe 'POST #chat_completions' do
    context 'when the prompt is provided' do
      it 'creates user and assistant messages' do
        post :chat_completions, params: { chat_id: chat.id, prompt: 'Fishing tips' }, format: :turbo_stream
        expect(chat.messages.where(role: 'user').count).to eq(1)
        expect(chat.messages.where(role: 'assistant').count).to eq(1)
      end
    end

    context 'when AI usage exceeds limit' do
      before do
        allow(controller).to receive(:check_ai_usage).and_raise(AiUsageError)
      end

      it 'creates a user message and assistant error message' do
        post :chat_completions, params: { chat_id: chat.id, prompt: 'Fishing tips' }, format: :turbo_stream
        expect(chat.messages.where(role: 'user').count).to eq(1)
        expect(
          chat.messages.where(role: 'assistant').last.content
        ).to eq('You have exceeded your AI usage limit for today.')
      end
    end
  end

  describe 'per-user usage limits' do
    let(:mock_azure_service) do
      instance_double(AzureService, generate_text: 'Here are some fishing tips.')
    end

    before { allow(AzureService).to receive(:new).and_return(mock_azure_service) }

    it 'blocks the user once their own daily limit is reached' do
      AiController::USER_PROMPT_LIMIT.times do
        ThrottleLog.create!(user_id: user.id, ip: '1.2.3.4', path: '/ai/fishing_guide',
                            request_method: 'POST', timestamp: Time.current)
      end

      post :chat_completions, params: { chat_id: chat.id, prompt: 'More tips' }, format: :turbo_stream

      expect(chat.messages.where(role: 'assistant').last.content)
        .to eq('You have exceeded your AI usage limit for today.')
    end

    it 'does not count another user sharing the same IP against this user' do
      other = create(:user)
      AiController::USER_PROMPT_LIMIT.times do
        ThrottleLog.create!(user_id: other.id, ip: '1.2.3.4', path: '/ai/fishing_guide',
                            request_method: 'POST', timestamp: Time.current)
      end

      post :chat_completions, params: { chat_id: chat.id, prompt: 'My turn' }, format: :turbo_stream

      expect(chat.messages.where(role: 'assistant').last.content).to eq('Here are some fishing tips.')
    end
  end

  describe 'guest access (not signed in)' do
    let(:mock_azure_service) do
      instance_double(AzureService, generate_text: 'Try the flats at dawn.')
    end

    before do
      sign_out user
      allow(controller).to receive(:authenticate_user!).and_call_original
      allow(AzureService).to receive(:new).and_return(mock_azure_service)
    end

    describe 'GET #chat_index' do
      it 'allows guests and exposes remaining free prompts' do
        get :chat_index
        expect(response).to have_http_status(:ok)
        expect(assigns(:chat)).to be_nil
        expect(assigns(:guest_prompts_left)).to eq(AiController::GUEST_PROMPT_LIMIT)
      end
    end

    describe 'POST #chat_completions' do
      it 'answers with transient (unsaved) messages and does not create a Chat' do
        expect do
          post :chat_completions, params: { prompt: 'Where to fish?' }, format: :turbo_stream
        end.not_to(change(Chat, :count))
        expect(assigns(:question)).to be_a(Message).and(be_new_record)
        expect(assigns(:response).content).to eq('Try the flats at dawn.')
        expect(assigns(:guest_prompts_left)).to eq(AiController::GUEST_PROMPT_LIMIT - 1)
      end

      # Regression guard: log_ai_usage is the first place a guest request touches
      # the user_id column. Before throttle_logs.user_id existed, this 500'd with
      # ActiveModel::UnknownAttributeError. Exercise the real ThrottleLog.create.
      it 'logs usage as a ThrottleLog with a nil user_id and succeeds' do
        expect do
          post :chat_completions, params: { prompt: 'Where to fish?' }, format: :turbo_stream
        end.to change(ThrottleLog, :count).by(1)

        expect(response).to have_http_status(:ok)
        log = ThrottleLog.last
        expect(log.user_id).to be_nil
        expect(log.path).to include('/ai/fishing_guide')
        expect(log.request_method).to eq('POST')
        expect(log.ip).to be_present
      end

      context 'when the free limit is exhausted' do
        before { allow(controller).to receive(:guest_prompts_left).and_return(0) }

        it 'shows the signup wall instead of an answer' do
          post :chat_completions, params: { prompt: 'One more?' }, format: :turbo_stream
          expect(assigns(:signup_wall)).to be(true)
          expect(assigns(:response)).to be_nil
        end

        it 'does not log usage when the wall is shown' do
          expect do
            post :chat_completions, params: { prompt: 'One more?' }, format: :turbo_stream
          end.not_to(change(ThrottleLog, :count))
        end
      end
    end
  end

  describe 'POST #find_bait_shops' do
    let(:user) { create(:user) }
    let(:spot) { create(:spot, user_ids: [user.id]) }

    context 'when the spot is updated successfully' do
      it 'updates the strategy and shows a success notice' do
        allow_any_instance_of(AzureService).to receive(:generate_text).and_return('Updated strategy')
        post :find_bait_shops, params: { spot_id: spot.id }, format: :turbo_stream
        expect(spot.reload.strategy).to eq('Updated strategy')
        expect(flash.now[:notice]).to eq('Spot was successfully updated.')
      end
    end

    context 'when an AI usage error occurs' do
      before do
        allow(controller).to receive(:check_ai_usage).and_raise(AiUsageError.new('AI limit reached'))
      end

      it 'shows an error message' do
        post :find_bait_shops, params: { spot_id: spot.id }, format: :turbo_stream
        expect(flash.now[:error]).to include('AI limit reached')
      end
    end
  end
end
