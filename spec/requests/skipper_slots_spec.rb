# frozen_string_literal: true

require 'rails_helper'

# When every Skipper slot is taken (Azure is slow), one more question gets a
# friendly line straight away. It never reaches Azure, so it isn't counted
# against anyone's prompts and isn't an error.
RSpec.describe 'Skipper with every slot taken', :sentry_capture, type: :request do
  let(:headers) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:azure) { instance_double(AzureService, generate_text: 'Try the weed line.') }

  before do
    allow(AzureService).to receive(:new).and_return(azure)
    allow(TurnstileVerifier).to receive(:verify).and_return(true)
    allow(SkipperSlots).to receive(:hold).and_raise(SkipperSlots::Busy)
  end

  def ask(**params)
    post ai_fishing_guide_path, params: { prompt: 'Where are the bass?' }.merge(params), headers: headers
  end

  def expect_free_refusal
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Skipper is busy helping another angler')
    expect(azure).not_to have_received(:generate_text)
    expect_nothing_counted
  end

  def expect_nothing_counted
    expect(ThrottleLog.count).to eq(0)
    expect(SkipperDailyReport.sum(:answer_errors)).to eq(0)
    expect(sentry_error_events).to be_empty
  end

  it 'tells a guest to try again, and the try is free' do
    ask

    expect_free_refusal
    expect(controller.instance_variable_get(:@guest_prompts_left)).to eq(AiController::GUEST_PROMPT_LIMIT)
  end

  it 'tells a member to try again, and keeps their question in the chat' do
    user = create(:user)
    chat = user.chats.create!
    sign_in user
    ask(chat_id: chat.id)

    expect_free_refusal
    expect(chat.messages.order(:id).pluck(:role)).to eq(%w[user assistant])
    expect(chat.messages.first.content).to eq('Where are the bass?')
  end

  it 'takes a slot for each question that is asked' do
    allow(SkipperSlots).to receive(:hold).and_call_original
    ask

    expect(SkipperSlots).to have_received(:hold).once
    expect(response.body).to include('Try the weed line.')
    expect(ThrottleLog.count).to eq(1)
  end
end
