# frozen_string_literal: true

FactoryBot.define do
  factory :comment do
    association :user
    association :commentable, factory: :post
    body { Faker::Lorem.sentence }

    trait :on_spot do
      association :commentable, factory: :spot
    end
  end
end
