# frozen_string_literal: true

FactoryBot.define do
  factory :email_prospect do
    sequence(:email) { |n| "prospect#{n}@example.com" }
  end
end
