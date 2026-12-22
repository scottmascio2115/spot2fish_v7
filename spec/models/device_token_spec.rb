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
