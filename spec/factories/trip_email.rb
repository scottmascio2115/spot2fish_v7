# frozen_string_literal: true

FactoryBot.define do
  factory :trip_email do
    email { Faker::Internet.email }
    trip { association :trip }
  end
end
