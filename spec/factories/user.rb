# frozen_string_literal: true

FactoryBot.define do
  factory :user do
    email { Faker::Internet.email }
    password { 'password' }
    password_confirmation { 'password' }
    agreed_to_terms { true }
    email_enrolled { true }
    birthdate { 25.years.ago.to_date }
    confirmed_at { Time.current } # :confirmable is on; factory users are usable by default

    trait :admin do
      admin { true }
    end

    trait :unconfirmed do
      confirmed_at { nil }
    end

    trait :official do
      official { true }
    end

    trait :not_agreed_to_terms do
      agreed_to_terms { false }
    end

    trait :not_email_enrolled do
      email_enrolled { true }
    end
  end
end
