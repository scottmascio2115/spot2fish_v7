# frozen_string_literal: true

FactoryBot.define do
  factory :catch do
    association :user
    association :fish
    spot { association :spot, users: [user] }
    caught_at { 1.day.ago }
    weight { 2.5 }
    length { 14.0 }
    bait_used { 'Spinnerbait' }

    trait :public do
      public { true }
    end

    # A catch logged without a spot — spots are optional on a catch.
    trait :spotless do
      spot { nil }
    end

    # A catch with a photo attached — the gate for trophy eligibility.
    trait :with_photo do
      after(:build) do |catch|
        catch.photo.attach(io: StringIO.new('img'), filename: 'catch.png', content_type: 'image/png')
      end
    end
  end
end
