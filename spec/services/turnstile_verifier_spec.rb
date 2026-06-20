# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TurnstileVerifier do
  describe '.verify' do
    context 'when no secret key is configured' do
      before { allow(described_class).to receive(:secret_key).and_return(nil) }

      it 'skips verification and returns true so local/test flows are not blocked' do
        expect(described_class.verify('anything')).to be(true)
      end
    end

    context 'when a secret key is configured' do
      before { allow(described_class).to receive(:secret_key).and_return('test-secret') }

      it 'returns false for a blank token without calling Cloudflare' do
        expect(described_class.verify(nil)).to be(false)
      end

      def cloudflare_response(success:)
        instance_double(HTTParty::Response, success?: true, body: { success: success }.to_json)
      end

      it 'returns true when Cloudflare reports success' do
        allow(described_class).to receive(:post).and_return(cloudflare_response(success: true))

        expect(described_class.verify('tok', remoteip: '1.2.3.4')).to be(true)
      end

      it 'returns false when Cloudflare reports failure' do
        allow(described_class).to receive(:post).and_return(cloudflare_response(success: false))

        expect(described_class.verify('tok')).to be(false)
      end

      it 'fails closed (returns false) when the request errors out' do
        allow(described_class).to receive(:post).and_raise(Net::OpenTimeout)

        expect(described_class.verify('tok')).to be(false)
      end
    end
  end
end
