# frozen_string_literal: true

FactoryBot.define do
  factory :chat do
    user { association :user }
  end
end
