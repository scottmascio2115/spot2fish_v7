# frozen_string_literal: true

FactoryBot.define do
  factory :spot do
    name { Faker::Company.bs }
  end
end
