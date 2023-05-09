# frozen_string_literal: true

FactoryBot.define do
  factory :label do
    name { Faker::Lorem.word }
    description { Faker::Lorem.sentence }
    color { Faker::Color.hex_color }
    user { association :user }
  end
end
