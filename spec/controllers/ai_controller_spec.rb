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

    context 'when an error occurs' do
      before do
        allow(mock_azure_service).to receive(:generate_text).and_raise(StandardError, 'Something went wrong')
      end

      it 'creates a logger message and an assistant error message' do
        post :chat_completions, params:, format: :turbo_stream
        chat.reload
        expect(chat.messages.last(3).map(&:role)).to eq(%w[logger user assistant])
        expect(chat.messages.last.content).to eq('Oops! Something went wrong.')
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
