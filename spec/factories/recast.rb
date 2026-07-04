# frozen_string_literal: true

FactoryBot.define do
  factory :recast do
    association :user
    association :post
  end
end
