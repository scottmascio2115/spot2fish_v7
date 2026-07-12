# frozen_string_literal: true

FactoryBot.define do
  factory :spot do
    social_media { %w[Twitter Instagram].sample }
    name { Faker::Lorem.word }
    social_media_id { Faker::Number.decimal(l_digits: 3, r_digits: 2) }
    image { Faker::LoremFlickr.image(size: '300x300') }
    text { Faker::Lorem.paragraphs(number: 2).join("\n\n") }
    location { Faker::Address.city }
    date { Faker::Date.between(from: '2021-01-01', to: '2023-12-31') }
    rank { Faker::Number.between(from: 1, to: 10) }
    avatar { Faker::Avatar.image(slug: name, size: '300x300', format: 'png') }
    extlocation { Faker::Address.street_address }
    social_media_id_str { Faker::Number.number(digits: 10).to_s }
    picture { Faker::LoremFlickr.image(size: '300x300') }
    city { Faker::Address.city }
    state { Faker::Address.state }
    address { Faker::Address.street_address }
    country { Faker::Address.country }
    visibility { :private_spot }
    saltwater { Faker::Boolean.boolean }
    freshwater { Faker::Boolean.boolean }
    strategy { Faker::Lorem.sentences(number: 3).join(' ') }
    # Deterministic: verified public spots show exact coords to everyone, so
    # random verification would make privacy specs flaky.
    verified { false }
    deleted_at { nil }
    picture_file_name { Faker::File.file_name(dir: '', name:, ext: 'png') }
    picture_content_type { 'image/png' }
    picture_file_size { Faker::Number.between(from: 10_000, to: 500_000) }
    picture_updated_at { Faker::Time.between(from: '2021-01-01', to: '2023-12-31', format: :default) }
    lat { Faker::Address.latitude }
    long { Faker::Address.longitude }

    trait :public do
      visibility { :public_spot }
    end

    trait :shared do
      visibility { :shared }
    end
  end
end
