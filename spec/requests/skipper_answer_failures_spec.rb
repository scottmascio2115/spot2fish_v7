# frozen_string_literal: true

require 'rails_helper'

# When Azure fails, the angler sees a friendly line and nothing else happens.
# That used to be the end of it: nobody knew. Now the failure is counted for
# the daily report and sent to Sentry, without the prompt and without changing
# what the angler sees or what the caps count.
RSpec.describe 'Skipper answer failures', :sentry_capture, type: :request do
  include WebMock::API

  let(:azure_url) { 'https://skipper.example.test/openai/deployments/skipper/chat/completions' }
  let(:turbo_headers) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:prompt) { 'my secret honey hole at 27.951234 -82.456789' }

  around do |example|
    WebMock.enable!
    WebMock.disable_net_connect!(allow_localhost: true)
    example.run
  ensure
    WebMock.reset!
    WebMock.disable!
  end

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('azure_url', nil).and_return(azure_url)
    allow(ENV).to receive(:fetch).with('azure_api_key', nil).and_return('test-azure-key')
    stub_request(:post, TurnstileVerifier::VERIFY_URL).to_return(status: 200, body: { success: true }.to_json)
  end

  def errors_today
    SkipperDailyReport.find_by(day: Time.current.utc.to_date)&.answer_errors.to_i
  end

  def ask(**params)
    post ai_fishing_guide_path, params: { prompt: prompt, 'cf-turnstile-response' => 'token' }.merge(params),
                                headers: turbo_headers
  end

  describe 'a guest prompt Azure refuses' do
    before do
      stub_request(:post, azure_url).to_return(status: 429, body: '{"error":{"code":"429"}}')
      ask
    end

    it 'still shows the fallback line' do
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Skipper is busy helping another angler')
    end

    it 'is counted for the daily report' do
      expect(errors_today).to eq(1)
    end

    it 'is sent to Sentry as a warning tagged skipper, without the prompt' do
      event = sent(sentry_error_events.sole)

      expect(event['level']).to eq('warning')
      expect(event['tags']).to include('source' => 'skipper')
      expect(event['exception']['values'].last).to include('type' => 'AzureService::AzureServiceError',
                                                           'value' => a_string_including('429'))
      expect(everything_sent).not_to include('honey hole')
      expect(everything_sent).not_to include('27.951234')
    end

    it 'still counts the prompt against the caps, as before' do
      expect(ThrottleLog.count).to eq(1)
    end
  end

  describe 'a signed-in prompt that times out' do
    let(:user) { create(:user) }
    let(:chat) { user.chats.create! }

    before do
      stub_request(:post, azure_url).to_timeout
      sign_in user
      ask(chat_id: chat.id)
    end

    it 'shows the fallback line, counts the failure and reports it' do
      expect(response.body).to include('Skipper hit a snag')
      expect(errors_today).to eq(1)
      expect(sent(sentry_error_events.sole)['tags']).to include('source' => 'skipper')
      expect(everything_sent).not_to include('honey hole')
    end
  end

  it 'counts nothing when Azure answers' do
    body = { choices: [{ message: { role: 'assistant', content: 'Reds bite at dawn.' } }] }.to_json
    stub_request(:post, azure_url).to_return(status: 200, body: body, headers: { 'Content-Type' => 'application/json' })

    ask

    expect(response.body).to include('Reds bite at dawn')
    expect(errors_today).to eq(0)
    expect(sentry_events).to be_empty
  end

  it 'counts nothing for a prompt refused by a cap before Azure is called' do
    create_list(:throttle_log, AiController::GUEST_PROMPT_LIMIT, ip: '127.0.0.1')

    ask

    expect(errors_today).to eq(0)
    expect(sentry_events).to be_empty
  end
end
