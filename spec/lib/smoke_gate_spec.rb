# frozen_string_literal: true

require 'rails_helper'

# SmokeGate decides which requests may skip Turnstile and create or delete
# throwaway accounts in production. The request specs prove the routes; these
# pin each rule on its own, so a loosened comparison cannot hide behind them.
RSpec.describe SmokeGate do
  let(:token) { 'smoke-secret-token-abc123' }
  let(:account) { 'smoke-account@example.test' }
  let(:signup) { 'smoke-signup-0123456789abcdef@spot2fish-smoke.invalid' }

  # ENV and the credentials file, both stubbed: nothing here reads the real ones.
  def configure(env_token: nil, env_email: nil, credentials_token: nil, credentials_email: nil)
    allow(ENV).to receive(:[]).and_call_original
    { 'SMOKE_TEST_TOKEN' => env_token, 'SMOKE_TEST_EMAIL' => env_email }.each do |name, value|
      allow(ENV).to receive(:[]).with(name).and_return(value)
    end
    allow(Rails.application.credentials).to receive_messages(SMOKE_TEST_TOKEN: credentials_token,
                                                             SMOKE_TEST_EMAIL: credentials_email)
  end

  def request_with(header)
    ActionDispatch::Request.new(header.nil? ? {} : { 'HTTP_X_SMOKE_TEST_TOKEN' => header })
  end

  describe '.secret and .account_email' do
    it 'read the environment first' do
      configure(env_token: token, env_email: account, credentials_token: 'other', credentials_email: 'other@x.test')

      expect([described_class.secret, described_class.account_email]).to eq([token, account])
    end

    it 'fall back to the credentials file when the environment is unset or empty' do
      [nil, ''].each do |unset|
        configure(env_token: unset, env_email: unset, credentials_token: token, credentials_email: account)

        expect([described_class.secret, described_class.account_email]).to eq([token, account])
      end
    end

    it 'are nil when neither is set, and when both are empty strings' do
      [nil, ''].each do |unset|
        configure(env_token: unset, env_email: unset, credentials_token: unset, credentials_email: unset)

        expect([described_class.secret, described_class.account_email]).to eq([nil, nil])
      end
    end
  end

  describe '.token?' do
    it 'is true only for the exact configured secret' do
      configure(env_token: token)

      expect(described_class.token?(request_with(token))).to be(true)
      [nil, '', 'wrong', token.upcase, "#{token} ", token[0..-2]].each do |sent|
        expect(described_class.token?(request_with(sent))).to be(false), sent.inspect
      end
    end

    it 'is false for every request when no secret is configured, an empty header included' do
      configure

      [nil, '', token].each do |sent|
        expect(described_class.token?(request_with(sent))).to be(false), sent.inspect
      end
    end
  end

  describe '.signup_email?' do
    it 'accepts the reserved pattern, ignoring case and surrounding spaces' do
      [signup, signup.upcase, "  #{signup}\n"].each do |email|
        expect(described_class.signup_email?(email)).to be(true), email.inspect
      end
    end

    it 'rejects everything else' do
      [nil, '', 'angler@example.test', 'smoke-signup-0123456789abcde@spot2fish-smoke.invalid',
       'smoke-signup-0123456789abcdeg@spot2fish-smoke.invalid', "x#{signup}", "#{signup}.example.test",
       'smoke-signup-0123456789abcdef@spot2fish-smokeXinvalid'].each do |email|
        expect(described_class.signup_email?(email)).to be(false), email.inspect
      end
    end
  end

  describe '.account_email?' do
    it 'matches the configured address, ignoring case and surrounding spaces on either side' do
      configure(env_email: " #{account} ")

      [account, account.upcase, "  #{account}\n"].each do |email|
        expect(described_class.account_email?(email)).to be(true), email.inspect
      end
      [nil, '', 'angler@example.test', "x#{account}"].each do |email|
        expect(described_class.account_email?(email)).to be(false), email.inspect
      end
    end

    it 'is false for every address, a blank one included, when no account is configured' do
      configure

      [nil, '', account].each do |email|
        expect(described_class.account_email?(email)).to be(false), email.inspect
      end
    end
  end

  describe '.bypass? and .signup?' do
    before { configure(env_token: token, env_email: account) }

    it 'need the token and a smoke address together' do
      good = request_with(token)
      bad = request_with('wrong')

      expect(described_class.bypass?(good, account)).to be(true)
      expect(described_class.bypass?(good, signup)).to be(true)
      expect(described_class.bypass?(good, 'angler@example.test')).to be(false)
      expect(described_class.bypass?(bad, account)).to be(false)
      expect(described_class.bypass?(bad, signup)).to be(false)
    end

    it 'lets only a reserved sign-up address create a throwaway account' do
      expect(described_class.signup?(request_with(token), signup)).to be(true)
      expect(described_class.signup?(request_with(token), account)).to be(false)
      expect(described_class.signup?(request_with('wrong'), signup)).to be(false)
    end
  end
end
