# frozen_string_literal: true

FactoryBot.define do
  factory :message do
    role { 'logger' }
    content { Faker::Lorem.sentence }
  end
end
