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

  # Runtime env lookup (S2F-125, I-090 part 3). config/environments/test.rb sets
  # both TURNSTILE_* variables to "" at boot, so each case stubs its value,
  # including nil for "unset". Placeholders are fake.
  describe 'key lookup from the environment' do
    def stub_env(name, value)
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with(name, nil).and_return(value)
    end

    def stub_credential(name, value)
      allow(Rails.application.credentials).to receive(:dig).and_call_original
      allow(Rails.application.credentials).to receive(:dig).with(:turnstile, name).and_return(value)
    end

    it 'TURNSTILE_SECRET_KEY beats credentials; unset falls back; blank turns enforcement off ' \
       '(known gap, see I-090 notes)' do
      stub_credential(:secret_key, 'test-credential-secret')

      stub_env('TURNSTILE_SECRET_KEY', 'test-env-secret')
      expect(described_class.secret_key).to eq('test-env-secret')
      expect(described_class.configured?).to be(true)

      stub_env('TURNSTILE_SECRET_KEY', nil)
      expect(described_class.secret_key).to eq('test-credential-secret')
      expect(described_class.configured?).to be(true)

      # Known gap: `||` keeps "" instead of falling back to the credential.
      stub_env('TURNSTILE_SECRET_KEY', '')
      expect(described_class.secret_key).to eq('')
      expect(described_class.configured?).to be(false)
    end

    it 'TURNSTILE_SITE_KEY beats credentials; unset falls back; blank is returned as blank ' \
       '(known gap, see I-090 notes)' do
      stub_credential(:site_key, 'test-credential-site-key')

      stub_env('TURNSTILE_SITE_KEY', 'test-site-key')
      expect(described_class.site_key).to eq('test-site-key')

      stub_env('TURNSTILE_SITE_KEY', nil)
      expect(described_class.site_key).to eq('test-credential-site-key')

      stub_env('TURNSTILE_SITE_KEY', '')
      expect(described_class.site_key).to eq('')
    end

    it 'enforces only when the env secret is present' do
      stub_credential(:secret_key, nil)
      allow(described_class).to receive(:post)

      stub_env('TURNSTILE_SECRET_KEY', 'test-env-secret')
      expect(described_class.verify(nil)).to be(false)

      stub_env('TURNSTILE_SECRET_KEY', '')
      expect(described_class.verify(nil)).to be(true)

      expect(described_class).not_to have_received(:post)
    end
  end
end
