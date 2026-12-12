# frozen_string_literal: true

require 'rails_helper'

# Ways a prompt could reach Azure without being counted against Skipper's
# guest, per-user and global caps. Like ai_spend_limits_spec, the controller
# and AzureService run for real and only the Azure endpoint is faked, so the
# examples count billable calls.
RSpec.describe 'Skipper caps cannot be sidestepped', type: :request do
  include WebMock::API

  let(:azure_url) { 'https://skipper.example.test/openai/deployments/skipper/chat/completions' }
  let(:turbo_headers) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:azure_requests) { [] }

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
    body = { choices: [{ message: { role: 'assistant', content: 'Reds bite at dawn.' } }] }.to_json
    stub_request(:post, azure_url)
      .with { |request| azure_requests << request }
      .to_return(status: 200, body: body, headers: { 'Content-Type' => 'application/json' })
  end

  def ask(path: ai_fishing_guide_path, headers: turbo_headers, **params)
    post path, params: { prompt: 'where are the reds?', 'cf-turnstile-response' => 'token' }.merge(params),
               headers: headers
  end

  # A request Skipper cannot answer as a Turbo Stream used to be sent to Azure
  # first and fail to render afterwards, which skipped the usage log.
  unrenderable = {
    'a JSON Accept header' => { headers: { 'Accept' => 'application/json' } },
    'an HTML Accept header' => { headers: { 'Accept' => 'text/html' } },
    'a .json path' => { path: '/ai/fishing_guide.json' },
    'a .html path' => { path: '/ai/fishing_guide.html' },
    'a made-up format' => { path: '/ai/fishing_guide.nonsense' }
  }

  describe 'a guest' do
    unrenderable.each do |label, request_options|
      it "is refused before any Azure call when asking with #{label}" do
        (AiController::GUEST_PROMPT_LIMIT + 2).times { ask(**request_options) }

        expect(response).to have_http_status(:not_acceptable)
        expect(azure_requests).to be_empty
      end
    end

    # The allowance is per IP, not per spelling of the URL.
    ['/ai/fishing_guide.turbo_stream', '/ai/fishing_guide/'].each do |variant|
      it "gets no fresh allowance at #{variant}" do
        AiController::GUEST_PROMPT_LIMIT.times { ask }
        expect(azure_requests.size).to eq(AiController::GUEST_PROMPT_LIMIT)

        expect { ask(path: variant) }.not_to change(ThrottleLog, :count)

        expect(azure_requests.size).to eq(AiController::GUEST_PROMPT_LIMIT)
        expect(response.body).to include('free questions for today')
      end

      it "has prompts asked at #{variant} counted against the same allowance" do
        AiController::GUEST_PROMPT_LIMIT.times { ask(path: variant) }

        ask

        expect(azure_requests.size).to eq(AiController::GUEST_PROMPT_LIMIT)
        expect(ThrottleLog.distinct.pluck(:path)).to eq(['/ai/fishing_guide'])
      end
    end
  end

  describe 'a signed-in angler' do
    let(:user) { create(:user) }
    let(:chat) { create(:chat, user: user) }

    before { sign_in user }

    unrenderable.each do |label, request_options|
      it "is refused before any Azure call when asking with #{label}" do
        expect do
          (AiController::USER_PROMPT_LIMIT + 2).times { ask(chat_id: chat.id, **request_options) }
        end.not_to change(Message, :count)

        expect(response).to have_http_status(:not_acceptable)
        expect(azure_requests).to be_empty
      end
    end

    it 'is counted for every prompt that reached Azure, even when rendering the answer then fails' do
      allow_any_instance_of(AiController).to receive(:default_render).and_raise(ArgumentError, 'render failed')

      expect { ask(chat_id: chat.id) }.to raise_error(ArgumentError).and change(ThrottleLog, :count).by(1)

      expect(azure_requests.size).to eq(1)
    end

    it 'is not billed for a request that fails before Azure is called' do
      expect { ask(chat_id: 0) }.not_to change(ThrottleLog, :count)

      expect(azure_requests).to be_empty
    end

    it 'stores at most 150 words of a prompt refused at the daily limit' do
      create_list(:throttle_log, AiController::USER_PROMPT_LIMIT, user_id: user.id, timestamp: 1.hour.ago)

      ask(chat_id: chat.id, prompt: Array.new(5_000) { |i| "word#{i}" }.join(' '))

      expect(azure_requests).to be_empty
      expect(chat.messages.where(role: 'user').last.content.split.size).to eq(150)
    end
  end
end
