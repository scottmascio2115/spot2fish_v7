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
      before do
        allow(Rails.configuration.x).to receive(:turnstile_disabled).and_return(false)
        allow(described_class).to receive(:secret_key).and_return('test-secret')
      end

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

  # Runtime env lookup (S2F-125, I-090 part 3; S2F-139). Each case stubs the
  # variable, including nil for "unset". The test environment switches
  # Turnstile off with config.x.turnstile_disabled, so these examples turn the
  # switch off to exercise the real lookup. Placeholders are fake.
  describe 'key lookup from the environment' do
    before { allow(Rails.configuration.x).to receive(:turnstile_disabled).and_return(false) }

    def stub_env(name, value)
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with(name, nil).and_return(value)
    end

    def stub_credential(name, value)
      allow(Rails.application.credentials).to receive(:dig).and_call_original
      allow(Rails.application.credentials).to receive(:dig).with(:turnstile, name).and_return(value)
    end

    it 'TURNSTILE_SECRET_KEY beats credentials; unset or blank falls back to them' do
      stub_credential(:secret_key, 'test-credential-secret')

      stub_env('TURNSTILE_SECRET_KEY', 'test-env-secret')
      expect(described_class.secret_key).to eq('test-env-secret')
      expect(described_class.configured?).to be(true)

      [nil, '', '  '].each do |value|
        stub_env('TURNSTILE_SECRET_KEY', value)
        expect(described_class.secret_key).to eq('test-credential-secret'), "env #{value.inspect}"
        expect(described_class.configured?).to be(true), "env #{value.inspect}"
      end

      stub_credential(:secret_key, nil)
      stub_env('TURNSTILE_SECRET_KEY', '')
      expect(described_class.secret_key).to be_nil
      expect(described_class.configured?).to be(false)

      stub_credential(:secret_key, '')
      expect(described_class.secret_key).to be_nil
    end

    it 'TURNSTILE_SITE_KEY beats credentials; unset or blank falls back to them' do
      stub_credential(:site_key, 'test-credential-site-key')

      stub_env('TURNSTILE_SITE_KEY', 'test-site-key')
      expect(described_class.site_key).to eq('test-site-key')

      [nil, '', '  '].each do |value|
        stub_env('TURNSTILE_SITE_KEY', value)
        expect(described_class.site_key).to eq('test-credential-site-key'), "env #{value.inspect}"
      end

      stub_credential(:site_key, nil)
      stub_env('TURNSTILE_SITE_KEY', '')
      expect(described_class.site_key).to be_nil

      stub_credential(:site_key, '')
      expect(described_class.site_key).to be_nil
    end

    it 'enforces when the env secret or the credential is present' do
      allow(described_class).to receive(:post)

      stub_credential(:secret_key, nil)
      stub_env('TURNSTILE_SECRET_KEY', 'test-env-secret')
      expect(described_class.verify(nil)).to be(false)

      stub_credential(:secret_key, 'test-credential-secret')
      stub_env('TURNSTILE_SECRET_KEY', '')
      expect(described_class.verify(nil)).to be(false)

      stub_credential(:secret_key, nil)
      expect(described_class.verify(nil)).to be(true)

      expect(described_class).not_to have_received(:post)
    end
  end

  describe 'the test-environment switch' do
    # An unset config.x key answers an empty ActiveSupport::OrderedOptions
    # (truthy), not nil: only an explicit true may switch Turnstile off.
    it 'enforces in other environments, where config.x.turnstile_disabled is unset' do
      allow(described_class).to receive(:secret_key).and_return('test-env-secret')

      [ActiveSupport::OrderedOptions.new, nil, false].each do |unset|
        allow(Rails.configuration.x).to receive(:turnstile_disabled).and_return(unset)
        expect(described_class.configured?).to be(true), "switch #{unset.inspect}"
      end
    end

    it 'stays off while config.x.turnstile_disabled is set, whatever the keys' do
      expect(Rails.configuration.x.turnstile_disabled).to be(true)
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('TURNSTILE_SECRET_KEY', nil).and_return('test-env-secret')
      allow(Rails.application.credentials).to receive(:dig).and_call_original
      allow(Rails.application.credentials).to receive(:dig).with(:turnstile, :secret_key)
                                                           .and_return('test-credential-secret')
      allow(described_class).to receive(:post)

      expect(described_class.secret_key).to eq('test-env-secret')
      expect(described_class.configured?).to be(false)
      expect(described_class.verify(nil)).to be(true)
      expect(described_class).not_to have_received(:post)
    end
  end
end
