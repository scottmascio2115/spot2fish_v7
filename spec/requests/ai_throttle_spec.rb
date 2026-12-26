# frozen_string_literal: true

require 'rails_helper'

# Rack::Attack's ai/ip and ai/global throttles (config/initializers/rack_attack.rb)
# stop bursts of Skipper POSTs before AiController's daily caps or Azure see
# them. Azure is faked at the HTTP boundary as in ai_spend_limits_spec.rb, so
# "no Azure request" means no outbound call was made, and nothing is spent.
RSpec.describe 'Skipper network rate limits', type: :request do
  include WebMock::API

  include_context 'at the start of a throttle window'

  RSpec::Matchers.define_negated_matcher :not_change, :change

  let(:azure_url) { 'https://skipper.example.test/openai/deployments/skipper/chat/completions' }
  let(:turbo_headers) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:breather) { 'Skipper needs a breather' }
  let(:azure_requests) { [] }

  # Rack::Attack counts in Rails.cache, a :null_store in test, so nothing would
  # be counted. Give each example its own memory store (nothing shared through
  # Redis or across worktrees) and put the original back afterwards.
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rack::Attack.cache.store = original
  end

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
      .to_return(status: 200, body:, headers: { 'Content-Type' => 'application/json' })
  end

  def ask(path = ai_fishing_guide_path, env: {}, **params)
    post path, params: { prompt: 'where are the reds?', 'cf-turnstile-response' => 'token' }.merge(params),
               headers: turbo_headers, env:
  end

  def expect_not_throttled
    expect(response).not_to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to be_nil
  end

  # The responder's plain-text answer, from the named throttle: the request
  # never reached AiController.
  def expect_throttled_by(name)
    expect(request.env['rack.attack.matched']).to eq(name)
    expect(response).to have_attributes(status: 429, media_type: 'text/plain')
    expect(response.body).to include(breather)
  end

  describe 'one signed-in member from one address' do
    let(:user) { create(:user) }
    let(:chat) { user.chats.create! }

    before { sign_in user }

    # Requests 11 to 15 get the app's own daily-cap answer (not a 429), which is
    # why the refusal is identified by the throttle name, not by its status.
    it 'lets 15 Skipper requests from one address through, then 429s the 16th before the app or Azure' do
      15.times do |i|
        ask(prompt: "question #{i}", chat_id: chat.id)
        expect_not_throttled
      end
      expect(azure_requests.size).to eq(AiController::USER_PROMPT_LIMIT)

      expect { ask(prompt: 'one too many', chat_id: chat.id) }
        .to not_change(Message, :count).and(not_change(azure_requests, :size))

      expect_throttled_by('ai/ip')
    end

    it 'counts .json and trailing-slash spellings against the same per-address limit' do
      spellings = [ai_fishing_guide_path, "#{ai_fishing_guide_path}.json", "#{ai_fishing_guide_path}/"]
      15.times do |i|
        ask(spellings[i % 3], prompt: "question #{i}", chat_id: chat.id)
        expect_not_throttled
      end

      expect { ask("#{ai_fishing_guide_path}.json", chat_id: chat.id) }.not_to change(azure_requests, :size)
      expect_throttled_by('ai/ip')
      expect { ask("#{ai_fishing_guide_path}/", chat_id: chat.id) }.not_to change(azure_requests, :size)
      expect_throttled_by('ai/ip')
      # The plain spelling, too: one counter for all three.
      expect { ask(chat_id: chat.id) }.not_to change(azure_requests, :size)
      expect_throttled_by('ai/ip')
    end

    # Rack's req.ip honours a client-sent Forwarded header, which the platform
    # router does not rewrite: a made-up address per request would give every
    # POST a fresh counter and ai/ip would never trip.
    it 'counts a client that makes up a new Forwarded address per request against its real address' do
      15.times do |i|
        ask(env: { 'HTTP_FORWARDED' => "for=198.51.100.#{i + 1}" }, prompt: "question #{i}", chat_id: chat.id)
        expect_not_throttled
      end

      expect { ask(env: { 'HTTP_FORWARDED' => 'for=198.51.100.99' }, chat_id: chat.id) }
        .not_to change(azure_requests, :size)

      expect_throttled_by('ai/ip')
    end

    it 'does not count opening the chat' do
      16.times do
        get ai_fishing_guide_path
        expect(response).to have_http_status(:ok)
        expect_not_throttled
      end

      ask(chat_id: chat.id)

      expect_not_throttled
      expect(response).to have_http_status(:ok)
      expect(azure_requests.size).to eq(1)
    end
  end

  describe 'guests across many addresses' do
    def guest_address(index) = "10.9.#{index / 250}.#{(index % 250) + 1}"

    # One request per address, so neither ai/ip nor the guest cap of 3 trips:
    # only the app-wide minute cap can refuse the 61st.
    it 'lets 60 Skipper requests a minute through across many addresses, then 429s the 61st' do
      60.times do |i|
        ask(env: { 'REMOTE_ADDR' => guest_address(i) })
        expect_not_throttled
        expect(response).to have_http_status(:ok)
      end
      # Each guest request reached the app and logged a use, so the
      # "no ThrottleLog row" check below can fail.
      expect(ThrottleLog.where(ip: guest_address(0)).count).to eq(1)
      expect(ThrottleLog.count).to eq(60)
      expect(azure_requests.size).to eq(60)

      expect { ask(env: { 'REMOTE_ADDR' => guest_address(60) }) }
        .to not_change(ThrottleLog, :count).and(not_change(azure_requests, :size))

      expect_throttled_by('ai/global')
    end
  end
end
