# frozen_string_literal: true

FactoryBot.define do
  factory :fish do
    sequence(:name) { |n| "#{Faker::Creature::Animal.name.capitalize} ##{n}" }
    scientific_name { nil }
    water_type { %w[freshwater saltwater both].sample }
    common_baits { 'Worms, minnows' }
    typical_size_range { '1-5 lbs' }
  end
end
