# frozen_string_literal: true

# Assuming you have the Faker and Factory Bot gems installed

FactoryBot.define do
  factory :trip do
    name { Faker::Lorem.word }
    start_date { Faker::Time.between(from: DateTime.now - 30, to: DateTime.now) }
    end_date { Faker::Time.between(from: start_date, to: start_date + 10.days) }
  end
end
