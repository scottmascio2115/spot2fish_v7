# frozen_string_literal: true

FactoryBot.define do
  factory :throttle_log do
    ip { '1.2.3.4' }
    path { '/ai/fishing_guide' }
    request_method { 'POST' }
    timestamp { Time.current }
    user_id { nil } # guest usage by default

    trait :for_user do
      user_id { create(:user).id }
    end
  end
end
