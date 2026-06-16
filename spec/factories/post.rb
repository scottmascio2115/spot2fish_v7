# frozen_string_literal: true

FactoryBot.define do
  factory :post do
    association :user
    body { Faker::Lorem.sentence }
  end
end
