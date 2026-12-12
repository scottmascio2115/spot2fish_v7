# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AzureService do
  subject(:service) { described_class.new }

  let(:success_body) do
    { 'choices' => [{ 'message' => { 'content' => 'Try topwater at dawn.' } }] }.to_json
  end

  def stub_post(code: 200, body: success_body)
    response = instance_double(HTTParty::Response, success?: (200..299).cover?(code), code:, body:)
    allow(described_class).to receive(:post).and_return(response)
    response
  end

  describe '#generate_text' do
    it 'prepends the grounding prompt and sends a single user message for a String input' do
      stub_post
      service.generate_text('Where should I fish?')

      expect(described_class).to have_received(:post) do |_url, options|
        messages = JSON.parse(options[:body])['messages']
        expect(messages.first).to eq('role' => 'system', 'content' => AzureService::GROUNDING_PROMPT)
        expect(messages.last).to eq('role' => 'user', 'content' => 'Where should I fish?')
      end
    end

    it 'forwards a conversation history array after the system message' do
      stub_post
      history = [
        { role: 'user', content: 'Best lure for bass?' },
        { role: 'assistant', content: 'A spinnerbait.' },
        { role: 'user', content: 'What about at night?' }
      ]
      service.generate_text(history)

      expect(described_class).to have_received(:post) do |_url, options|
        roles = JSON.parse(options[:body])['messages'].map { |m| m['role'] }
        expect(roles).to eq(%w[system user assistant user])
      end
    end

    it 'returns the assistant content on success' do
      stub_post
      expect(service.generate_text('hi')).to eq('Try topwater at dawn.')
    end

    it 'raises AzureServiceError on a non-success response' do
      stub_post(code: 500, body: 'boom')
      expect { service.generate_text('hi') }.to raise_error(AzureService::AzureServiceError)
    end

    it 'raises AzureServiceError when the body has no content' do
      stub_post(body: { 'choices' => [] }.to_json)
      expect { service.generate_text('hi') }.to raise_error(AzureService::AzureServiceError)
    end

    it 'names the HTTP status when Azure refuses, even if the body looks like an answer' do
      stub_post(code: 429)

      expect { service.generate_text('hi') }
        .to raise_error(AzureService::AzureServiceError, 'Azure request failed (429)')
    end

    it 'says so when the body is not JSON' do
      stub_post(body: 'not json')

      expect { service.generate_text('hi') }
        .to raise_error(AzureService::AzureServiceError, /\AAzure returned an unparseable response: /)
    end

    it 'returns the first choice when Azure sends several' do
      stub_post(body: { 'choices' => [{ 'message' => { 'content' => 'first' } },
                                      { 'message' => { 'content' => 'second' } }] }.to_json)

      expect(service.generate_text('hi')).to eq('first')
    end

    it 'sends only the role and content of each message of a history, keyed by symbols or strings' do
      stub_post
      service.generate_text([{ role: 'user', content: 'Best lure for bass?', id: 7, chat_id: 3 },
                             { 'role' => 'assistant', 'content' => 'A spinnerbait.' }])

      expect(described_class).to have_received(:post) do |_url, options|
        expect(JSON.parse(options[:body])['messages'].drop(1)).to eq(
          [{ 'role' => 'user', 'content' => 'Best lure for bass?' },
           { 'role' => 'assistant', 'content' => 'A spinnerbait.' }]
        )
      end
    end
  end

  # Cost and latency bounds: an answer may not run past 250 tokens and a slow
  # Azure may not hold a web worker for more than 20 seconds.
  describe 'the bounds on one call' do
    it 'are 250 output tokens and a 20 second timeout' do
      expect([described_class::DEFAULT_MAX_TOKENS, described_class::REQUEST_TIMEOUT]).to eq([250, 20])
    end

    it 'sends both with every request' do
      stub_post
      service.generate_text('hi')

      expect(described_class).to have_received(:post) do |_url, options|
        expect(options[:timeout]).to eq(20)
        expect(JSON.parse(options[:body])['max_tokens']).to eq(250)
      end
    end

    it 'keeps the system prompt on one line and asks for 150 words or less' do
      expect(described_class::GROUNDING_PROMPT).not_to include("\n")
      expect(described_class::GROUNDING_PROMPT).to end_with('Keep answers concise — 150 words or less.')
    end
  end

  describe 'where the endpoint and key come from' do
    before do
      allow(ENV).to receive(:fetch).and_call_original
      allow(Rails.application.credentials).to receive(:[]).and_call_original
      allow(Rails.application.credentials).to receive(:[]).with(:azure_url).and_return('https://credentials.example.test')
      allow(Rails.application.credentials).to receive(:[]).with(:azure_api_key).and_return('credentials-key')
      stub_post
    end

    def posted
      url = options = nil
      expect(described_class).to(have_received(:post) { |*args| url, options = args })
      [url, options[:headers]['api-key']]
    end

    it 'prefers the environment' do
      allow(ENV).to receive(:fetch).with('azure_url', nil).and_return('https://env.example.test')
      allow(ENV).to receive(:fetch).with('azure_api_key', nil).and_return('env-key')

      service.generate_text('hi')

      expect(posted).to eq(['https://env.example.test', 'env-key'])
    end

    it 'falls back to the credentials file' do
      allow(ENV).to receive(:fetch).with('azure_url', nil).and_return(nil)
      allow(ENV).to receive(:fetch).with('azure_api_key', nil).and_return(nil)

      service.generate_text('hi')

      expect(posted).to eq(['https://credentials.example.test', 'credentials-key'])
    end
  end
end
