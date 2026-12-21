# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DeviceToken, type: :model do
  it 'is valid with a user, token, and platform' do
    expect(build(:device_token)).to be_valid
  end

  it 'requires a token' do
    expect(build(:device_token, token: nil)).not_to be_valid
  end

  it 'requires a non-blank token' do
    ['', '   '].each do |blank|
      device_token = build(:device_token, token: blank)

      expect(device_token).not_to be_valid
      expect(device_token.errors.of_kind?(:token, :blank)).to be(true)
    end
  end

  # S2F-141: APNs tokens may grow to 100 bytes, sent as 200 hex characters.
  it 'refuses a token longer than 200 characters' do
    device_token = build(:device_token, token: 'a' * 201)

    expect(device_token).not_to be_valid
    expect(device_token.errors.of_kind?(:token, :too_long)).to be(true)
  end

  it 'accepts a token of up to 200 characters' do
    expect(build(:device_token, token: 'a' * 200)).to be_valid
    expect(build(:device_token, token: SecureRandom.hex(32))).to be_valid
  end

  # QA (S2F-141): the cap counts characters, not bytes.
  it 'counts the 200-character cap in characters, not bytes' do
    expect(build(:device_token, token: 'é' * 200)).to be_valid

    over = build(:device_token, token: 'é' * 201)
    expect(over).not_to be_valid
    expect(over.errors.of_kind?(:token, :too_long)).to be(true)
  end

  it 'requires a platform' do
    [nil, ''].each do |missing|
      device_token = build(:device_token, platform: missing)

      expect(device_token).not_to be_valid
      expect(device_token.errors.of_kind?(:platform, :blank)).to be(true)
    end
  end

  it 'enforces global token uniqueness (a device follows its signed-in user)' do
    existing = create(:device_token)

    expect(build(:device_token, token: existing.token)).not_to be_valid
  end

  it 'is destroyed with its user so account deletion is never blocked' do
    device_token = create(:device_token)

    device_token.user.destroy!

    expect(described_class.exists?(device_token.id)).to be(false)
  end
end
