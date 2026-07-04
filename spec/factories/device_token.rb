# frozen_string_literal: true

FactoryBot.define do
  factory :device_token do
    user
    sequence(:token) { |n| "apns-token-#{n}-#{SecureRandom.hex(16)}" }
    platform { 'ios' }
    last_seen_at { Time.current }
  end
end
