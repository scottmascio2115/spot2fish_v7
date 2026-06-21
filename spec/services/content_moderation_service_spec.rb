# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ContentModerationService do
  def analysis_response(categories)
    instance_double(
      HTTParty::Response,
      success?: true,
      code: 200,
      body: { categoriesAnalysis: categories }.to_json
    )
  end

  describe '.configured?' do
    it 'is false when the endpoint or key is missing' do
      allow(described_class).to receive_messages(endpoint: nil, api_key: 'k')
      expect(described_class).not_to be_configured

      allow(described_class).to receive_messages(endpoint: 'https://x', api_key: nil)
      expect(described_class).not_to be_configured
    end

    it 'is true when both are present' do
      allow(described_class).to receive_messages(endpoint: 'https://x', api_key: 'k')
      expect(described_class).to be_configured
    end
  end

  describe '#analyze_image' do
    before { allow(described_class).to receive(:threshold).and_return(4) }

    it 'is safe when every category is below the threshold' do
      allow(described_class).to receive(:post).and_return(
        analysis_response([{ 'category' => 'Sexual', 'severity' => 2 },
                           { 'category' => 'Violence', 'severity' => 0 }])
      )

      result = described_class.new.analyze_image('bytes')

      expect(result).to be_safe
      expect(result.flagged).to be_empty
    end

    it 'flags categories at or above the threshold' do
      allow(described_class).to receive(:post).and_return(
        analysis_response([{ 'category' => 'Sexual', 'severity' => 6 },
                           { 'category' => 'Violence', 'severity' => 4 },
                           { 'category' => 'Hate', 'severity' => 2 }])
      )

      result = described_class.new.analyze_image('bytes')

      expect(result).not_to be_safe
      expect(result.summary).to eq('Sexual (6), Violence (4)')
    end

    it 'raises on a non-success response' do
      allow(described_class).to receive(:post)
        .and_return(instance_double(HTTParty::Response, success?: false, code: 429))

      expect { described_class.new.analyze_image('bytes') }
        .to raise_error(ContentModerationService::Error)
    end

    it 'raises on an unparseable body' do
      allow(described_class).to receive(:post)
        .and_return(instance_double(HTTParty::Response, success?: true, code: 200, body: 'not json'))

      expect { described_class.new.analyze_image('bytes') }
        .to raise_error(ContentModerationService::Error)
    end
  end
end
