# frozen_string_literal: true

FactoryBot.define do
  factory :throttle_log do
    ip { 'MyString' }
    path { 'MyString' }
    request_method { 'MyString' }
    timestamp { '2024-11-03 13:43:53' }
  end
end
