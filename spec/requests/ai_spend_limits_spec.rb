# frozen_string_literal: true

require 'rails_helper'

# Every other Skipper spec replaces AzureService with an instance_double (or
# stubs AzureService.post), so nothing proved how many billable HTTP calls a
# request really makes. Here AiController and AzureService both run for real
# and only the Azure OpenAI endpoint is faked (WebMock), so each example counts
# actual outbound requests against the limit stack.
RSpec.describe 'Skipper spend limits, end to end', type: :request do
  include WebMock::API

  let(:azure_url) { 'https://skipper.example.test/openai/deployments/skipper/chat/completions' }
  let(:turbo_headers) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:azure_requests) { [] }

  # `require 'webmock'` alone does not hook the HTTP adapters, so switch WebMock
  # on for these examples and restore the suite's prior state afterwards.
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
    # Turnstile is only consulted when keys are configured (locally, not in CI);
    # answer it at the HTTP boundary so both environments behave the same.
    stub_request(:post, TurnstileVerifier::VERIFY_URL)
      .to_return(status: 200, body: { success: true }.to_json)
  end

  def stub_azure(status: 200, answer: 'Reds bite at dawn near the mangroves.')
    body = { choices: [{ message: { role: 'assistant', content: answer } }] }.to_json
    stub_request(:post, azure_url)
      .with { |request| azure_requests << request }
      .to_return(status: status, body: body, headers: { 'Content-Type' => 'application/json' })
  end

  def ask(prompt = 'where are the reds?', **params)
    post ai_fishing_guide_path,
         params: { prompt: prompt, 'cf-turnstile-response' => 'token' }.merge(params),
         headers: turbo_headers
  end

  def sent_messages(request = azure_requests.last)
    JSON.parse(request.body).fetch('messages')
  end

  def fill_global_cap
    now = 1.hour.ago
    rows = Array.new(AiController::GLOBAL_DAILY_PROMPT_LIMIT) do |i|
      { ip: "10.0.#{i / 250}.#{i % 250}", path: '/ai/fishing_guide', request_method: 'POST',
        timestamp: now, created_at: now, updated_at: now }
    end
    ThrottleLog.insert_all(rows)
  end

  describe 'a guest' do
    it 'makes exactly one capped Azure call per prompt and logs one use' do
      stub_azure

      expect { ask }.to change(ThrottleLog, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Reds bite at dawn')
      expect(azure_requests.size).to eq(1)
      payload = JSON.parse(azure_requests.last.body)
      expect(payload['max_tokens']).to eq(AzureService::DEFAULT_MAX_TOKENS)
      expect(azure_requests.last.headers['Api-Key']).to eq('test-azure-key')
      expect(sent_messages).to eq(
        [{ 'role' => 'system', 'content' => AzureService::GROUNDING_PROMPT },
         { 'role' => 'user', 'content' => 'where are the reds?' }]
      )
      expect(ThrottleLog.last).to have_attributes(ip: '127.0.0.1', user_id: nil, path: '/ai/fishing_guide',
                                                  request_method: 'POST')
    end

    it 'stops calling Azure after the free daily prompts are used' do
      stub_azure

      AiController::GUEST_PROMPT_LIMIT.times { ask }
      expect(azure_requests.size).to eq(AiController::GUEST_PROMPT_LIMIT)

      expect { ask('one more?') }.not_to change(ThrottleLog, :count)

      expect(azure_requests.size).to eq(AiController::GUEST_PROMPT_LIMIT)
      expect(response.body).to include('free questions for today')
      expect(response.body).not_to include('Reds bite at dawn')
    end

    it 'gives the prompts back once the uses are more than a day old' do
      stub_azure
      create_list(:throttle_log, AiController::GUEST_PROMPT_LIMIT, ip: '127.0.0.1', timestamp: 25.hours.ago)

      ask

      expect(azure_requests.size).to eq(1)
    end

    it 'makes no Azure call once the real global daily cap is reached' do
      stub_azure
      fill_global_cap

      expect { ask }.not_to change(ThrottleLog, :count)

      expect(azure_requests).to be_empty
      expect(response.body).to include('swamped')
    end

    it 'sends at most 150 words of a long prompt to Azure' do
      stub_azure

      ask(Array.new(400) { |i| "word#{i}" }.join(' '))

      sent = sent_messages.last['content'].split
      expect(sent.size).to eq(150)
      expect(sent.last).to eq('word149')
    end

    it 'shows a fallback instead of a 500, without retrying, when Azure rate-limits' do
      stub_azure(status: 429)

      expect { ask }.to change(ThrottleLog, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Skipper is busy helping another angler')
      expect(azure_requests.size).to eq(1)
    end

    it 'shows a fallback instead of a 500, without retrying, when Azure times out' do
      stub_request(:post, azure_url).with { |request| azure_requests << request }.to_timeout

      ask

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Skipper is busy helping another angler')
      expect(azure_requests.size).to eq(1)
    end
  end

  describe 'a signed-in member' do
    let(:user) { create(:user) }
    let(:chat) { user.chats.create! }

    before { sign_in user }

    it 'makes exactly one Azure call per prompt and logs it against the member' do
      stub_azure

      expect { ask('tips please', chat_id: chat.id) }.to change(ThrottleLog.where(user_id: user.id), :count).by(1)

      expect(azure_requests.size).to eq(1)
      expect(chat.messages.order(:id).pluck(:role, :content)).to eq(
        [['user', 'tips please'], ['assistant', 'Reds bite at dawn near the mangroves.']]
      )
    end

    it 'stops calling Azure after the daily member limit, counted from real requests' do
      stub_azure

      AiController::USER_PROMPT_LIMIT.times { |i| ask("question #{i}", chat_id: chat.id) }
      expect(azure_requests.size).to eq(AiController::USER_PROMPT_LIMIT)

      ask('one too many', chat_id: chat.id)

      expect(azure_requests.size).to eq(AiController::USER_PROMPT_LIMIT)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('exceeded your AI usage limit')
    end

    it "does not let one member's usage block another member" do
      stub_azure
      create_list(:throttle_log, AiController::USER_PROMPT_LIMIT, user_id: create(:user).id, timestamp: 1.hour.ago)

      ask('tips please', chat_id: chat.id)

      expect(azure_requests.size).to eq(1)
    end

    it 'makes no Azure call once the real global daily cap is reached' do
      stub_azure
      fill_global_cap

      ask('tips please', chat_id: chat.id)

      expect(response).to have_http_status(:ok)
      expect(azure_requests).to be_empty
    end

    it 'does not bill a prompt that was refused before reaching Azure' do
      stub_azure
      create_list(:throttle_log, AiController::USER_PROMPT_LIMIT, user_id: user.id, timestamp: 1.hour.ago)

      expect { ask('one too many', chat_id: chat.id) }.not_to change(ThrottleLog, :count)
    end

    it 'sends Azure only the last few messages of a long conversation' do
      stub_azure
      20.times do |i|
        chat.messages.create!(role: i.even? ? 'user' : 'assistant', content: "old message #{i}",
                              created_at: (30 - i).minutes.ago)
      end
      chat.messages.create!(role: 'logger', content: 'Error in chat_completions: boom', created_at: 1.minute.ago)

      ask('and at night?', chat_id: chat.id)

      messages = sent_messages
      expect(messages.size).to eq(AiController::MAX_HISTORY_MESSAGES + 1)
      expect(messages.first).to eq('role' => 'system', 'content' => AzureService::GROUNDING_PROMPT)
      expect(messages.last).to eq('role' => 'user', 'content' => 'and at night?')
      expect(messages.pluck('role').uniq).to match_array(%w[system user assistant])
      expect(messages.pluck('content')).not_to include('old message 0')
    end

    it 'keeps the conversation and shows a fallback, without retrying, when Azure fails' do
      stub_azure(status: 500)

      expect { ask('tips please', chat_id: chat.id) }.to change(ThrottleLog, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Skipper hit a snag')
      expect(azure_requests.size).to eq(1)
      expect(chat.messages.where(role: 'user').pluck(:content)).to eq(['tips please'])
    end

    it "refuses to answer into another member's chat, with no Azure call" do
      stub_azure
      other_chat = create(:user).chats.create!

      ask('tips please', chat_id: other_chat.id)

      expect(response).to have_http_status(:not_found)
      expect(azure_requests).to be_empty
      expect(other_chat.messages).to be_empty
    end
  end

  # The examples above read the limits from the controller's constants, so they
  # stay green if a constant is changed. These pin the numbers themselves and
  # the exact boundary of each cap: a limit that drifts by one is a spend bug.
  describe 'the limits themselves' do
    def usage_rows(count, at: 1.hour.ago, **attributes)
      rows = Array.new(count) do |i|
        { ip: "10.1.#{i / 250}.#{i % 250}", path: '/ai/fishing_guide', request_method: 'POST',
          timestamp: at, created_at: at, updated_at: at }.merge(attributes)
      end
      ThrottleLog.insert_all(rows)
    end

    it 'are 3 a day for a guest, 10 for a member, 1,000 app-wide, with 6 messages of context' do
      expect([AiController::GUEST_PROMPT_LIMIT, AiController::USER_PROMPT_LIMIT,
              AiController::GLOBAL_DAILY_PROMPT_LIMIT, AiController::MAX_HISTORY_MESSAGES]).to eq([3, 10, 1_000, 6])
    end

    it 'serves a guest the third prompt of the day and refuses the fourth' do
      stub_azure
      create_list(:throttle_log, 2, ip: '127.0.0.1', timestamp: 1.hour.ago)

      ask
      expect(azure_requests.size).to eq(1)

      ask
      expect(azure_requests.size).to eq(1)
      expect(response.body).to include('Free questions used up for today')
      expect(response.body).not_to include('free question left', 'free questions left')
    end

    it 'serves a member the tenth prompt of the day and refuses the eleventh' do
      stub_azure
      user = create(:user)
      chat = user.chats.create!
      sign_in user
      create_list(:throttle_log, 9, user_id: user.id, timestamp: 1.hour.ago)

      ask('tenth', chat_id: chat.id)
      expect(azure_requests.size).to eq(1)

      ask('eleventh', chat_id: chat.id)
      expect(azure_requests.size).to eq(1)
    end

    it 'serves the thousandth prompt of the day app-wide and refuses the next one' do
      stub_azure
      usage_rows(999)

      ask
      expect(azure_requests.size).to eq(1)
      expect(ThrottleLog.count).to eq(1_000)

      ask
      expect(azure_requests.size).to eq(1)
      expect(response.body).to include('swamped')
    end

    it 'counts only the last 24 hours towards the app-wide cap' do
      stub_azure
      usage_rows(1_000, at: 25.hours.ago)

      ask

      expect(azure_requests.size).to eq(1)
    end

    it 'sends the system prompt plus exactly six messages of a long conversation, oldest first by time' do
      stub_azure
      user = create(:user)
      chat = user.chats.create!
      sign_in user
      # Written first, but dated newest: context is chosen by time, not by id.
      chat.messages.create!(role: 'assistant', content: 'latest answer', created_at: 1.minute.ago)
      8.times { |i| chat.messages.create!(role: 'user', content: "older #{i}", created_at: (20 - i).minutes.ago) }

      ask('and at night?', chat_id: chat.id)

      expect(sent_messages.pluck('content')).to eq(
        [AzureService::GROUNDING_PROMPT, 'older 4', 'older 5', 'older 6', 'older 7', 'latest answer', 'and at night?']
      )
    end
  end

  describe 'what a request sends and records' do
    it 'asks for beginner tips when a guest sends an empty prompt' do
      stub_azure

      ask('')

      expect(sent_messages.last).to eq('role' => 'user', 'content' => 'Give me fishing tips for beginners.')
    end

    it "verifies Turnstile with the token and the guest's IP address" do
      stub_azure
      allow(TurnstileVerifier).to receive(:verify).and_return(true)

      ask

      expect(TurnstileVerifier).to have_received(:verify).with('token', remoteip: '127.0.0.1')
    end

    it 'writes an Azure failure to the error log for a guest and for a member' do
      stub_azure(status: 500)
      allow(Rails.logger).to receive(:error)

      ask
      expect(Rails.logger).to have_received(:error).with(/Error in guest chat_completions: Azure request failed/)

      user = create(:user)
      sign_in user
      ask('tips please', chat_id: user.chats.create!.id)
      expect(Rails.logger).to have_received(:error).with(/Error in chat_completions: Azure request failed \(500\)/)
    end
  end
end
