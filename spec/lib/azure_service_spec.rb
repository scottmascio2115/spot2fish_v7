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
  end
end
