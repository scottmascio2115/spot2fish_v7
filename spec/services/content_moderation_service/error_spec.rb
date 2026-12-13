# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ContentModerationService::Error do
  def response(status, body = { error: { code: 'InvalidRequestBody', message: 'Not valid.' } }.to_json)
    instance_double(HTTParty::Response, code: status, body:)
  end

  describe '.from_response' do
    it 'returns the transient Error, not PermanentError, for 429 and every 5xx' do
      [429, 500, 502, 503, 504, 599].each do |status|
        error = described_class.from_response(response(status))

        expect(error).to be_an_instance_of(described_class), "status #{status} gave #{error.class}"
        expect(error.status).to eq(status)
      end
    end

    it 'returns PermanentError for every 4xx other than 429' do
      [400, 401, 403, 404, 408, 413, 415, 428, 430, 499].each do |status|
        error = described_class.from_response(response(status))

        expect(error).to be_an_instance_of(ContentModerationService::PermanentError),
                         "status #{status} gave #{error.class}"
        expect(error.status).to eq(status)
      end
    end

    it 'reads a string status code' do
      expect(described_class.from_response(response('400'))).to be_a(ContentModerationService::PermanentError)
      expect(described_class.from_response(response('503'))).to be_an_instance_of(described_class)
    end

    it "carries Azure's status, error code and error message in its readers and its message" do
      error = described_class.from_response(response(400))

      expect(error.azure_code).to eq('InvalidRequestBody')
      expect(error.azure_message).to eq('Not valid.')
      expect(error.message)
        .to eq('Content Safety request failed: status=400 code=InvalidRequestBody message=Not valid.')
    end

    it "strips control characters from Azure's code and message so they cannot forge log lines" do
      body = { error: { code: "Bad\e[31mCode\r\n", message: "line one\nFAKE LOG LINE\r\t\u0000end" } }.to_json
      error = described_class.from_response(response(400, body))

      expect(error.azure_code).to eq('Bad[31mCode')
      expect(error.azure_message).to eq('line oneFAKE LOG LINEend')
      expect(error.message).not_to match(/[[:cntrl:]]/)
    end

    it "cuts Azure's code and message to #{described_class::AZURE_MESSAGE_LIMIT} characters" do
      body = { error: { code: 'C' * 250, message: "#{'é' * 199}xyz" } }.to_json
      error = described_class.from_response(response(400, body))

      expect(described_class::AZURE_MESSAGE_LIMIT).to eq(200)
      expect(error.azure_code).to eq('C' * 200)
      expect(error.azure_message).to eq("#{'é' * 199}x")
      expect(error.azure_message).to be_valid_encoding
    end

    it 'counts the limit after stripping control characters' do
      body = { error: { message: "#{"\n" * 50}#{'a' * 250}" } }.to_json

      expect(described_class.from_response(response(400, body)).azure_message).to eq('a' * 200)
    end

    it "falls back to 'unknown' when the body cannot be parsed or has no error details" do
      ['<html>Bad Gateway</html>', '', nil, '[1, 2]', '"text"', '{}', '{"error": "flat"}',
       '{"error": {}}', '{"error": {"code": "", "message": "\n\r"}}'].each do |body|
        error = described_class.from_response(response(502, body))

        expect([error.azure_code, error.azure_message]).to eq(%w[unknown unknown]), "body #{body.inspect}"
        expect(error.message).to eq('Content Safety request failed: status=502 code=unknown message=unknown')
      end
    end

    it 'keeps the permanent/transient split when the body is unparseable' do
      expect(described_class.from_response(response(400, 'not json'))).to be_a(ContentModerationService::PermanentError)
      expect(described_class.from_response(response(500, 'not json'))).to be_an_instance_of(described_class)
    end
  end

  describe '.new' do
    it 'leaves the Azure details nil when built without a response' do
      error = described_class.new('Content Safety returned an unexpected response')

      expect(error.message).to eq('Content Safety returned an unexpected response')
      expect([error.status, error.azure_code, error.azure_message]).to eq([nil, nil, nil])
    end
  end
end
