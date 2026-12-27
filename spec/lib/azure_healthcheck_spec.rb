# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AzureHealthcheck do
  def result_for(label, results)
    results.find { |r| r[:label] == label }
  end

  describe '.run' do
    context 'when every service is configured and reachable' do
      before do
        allow(described_class).to receive_messages(azure_openai_configured?: true, azure_storage_configured?: true)
        allow(AzureService).to receive(:new).and_return(instance_double(AzureService, generate_text: 'pong'))
        moderation = instance_double(ContentModerationService, analyze_image: double(safe?: true))
        allow(ContentModerationService).to receive_messages(configured?: true, new: moderation)
        allow(described_class).to receive(:microsoft_service).and_return(fake_blob_service)
      end

      it 'reports OK for all three services' do
        results = described_class.run

        expect(results.pluck(:status)).to all(eq(:ok))
        expect(results.pluck(:label))
          .to contain_exactly('Azure OpenAI', 'Content Safety', 'Blob Storage')
        expect(result_for('Blob Storage', results)[:detail]).to match(/round-trip.*OK/)
      end

      # A service double that echoes whatever was uploaded back on download, so the
      # blob probe's round-trip comparison succeeds without touching the network.
      def fake_blob_service
        captured = nil
        # Plain double: the real AzureBlobService class isn't loaded in test
        # (azure-blob is require:false and this env uses disk storage).
        svc = double('AzureBlobService', container: 'test-container') # rubocop:disable RSpec/VerifiedDoubles -- AzureBlobService is not loaded in test (azure-blob is require: false)
        allow(svc).to receive(:upload) { |_key, io, **| captured = io.read }
        allow(svc).to receive(:download) { captured }
        allow(svc).to receive(:delete)
        svc
      end
    end

    context 'when a service is unreachable' do
      before do
        allow(described_class).to receive_messages(azure_openai_configured?: true, azure_storage_configured?: false)
        allow(AzureService).to receive(:new)
          .and_return(instance_double(AzureService).tap do |s|
            allow(s).to receive(:generate_text).and_raise(AzureService::AzureServiceError, 'boom')
          end)
        allow(ContentModerationService).to receive(:configured?).and_return(false)
      end

      it 'marks the failing service :fail with the error, and others still run' do
        results = described_class.run

        openai = result_for('Azure OpenAI', results)
        expect(openai[:status]).to eq(:fail)
        expect(openai[:detail]).to include('AzureService::AzureServiceError', 'boom')
      end

      it 'marks unconfigured services :skip, not :fail' do
        results = described_class.run

        expect(result_for('Content Safety', results)[:status]).to eq(:skip)
        expect(result_for('Blob Storage', results)[:status]).to eq(:skip)
        expect(result_for('Content Safety', results)[:detail]).to eq('not configured')
      end
    end
  end
end
