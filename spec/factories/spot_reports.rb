# frozen_string_literal: true

FactoryBot.define do
  # A bite report on a spot its author owns, unless a spot is given.
  factory :spot_report do
    association :user
    spot { association :spot, users: [user] }
    bite { :slow }
  end
end
