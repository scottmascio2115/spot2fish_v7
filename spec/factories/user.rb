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

    # An unconfirmed account. Skips Devise's create-time confirmation email so
    # unit/model specs don't render the mailer (whose scoped URL helpers only
    # bind through the real router); the confirmation email itself is covered by
    # the signup request spec, which does go through the router.
    trait :unconfirmed do
      confirmed_at { nil }
      after(:build, &:skip_confirmation_notification!)
    end

    trait :official do
      official { true }
    end

    trait :smoke_test do
      smoke_test { true }
    end

    trait :founder do
      founder { true }
      official { true }
    end

    trait :not_agreed_to_terms do
      agreed_to_terms { false }
    end

    trait :not_email_enrolled do
      email_enrolled { false }
    end
  end
end
