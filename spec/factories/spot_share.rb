# frozen_string_literal: true

FactoryBot.define do
  factory :spot_share do
    association :spot
    association :user
  end
end
