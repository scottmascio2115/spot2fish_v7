# frozen_string_literal: true

require 'csv'

namespace :us_fishing_spots do
  desc 'Import db/data/us_fishing_spots.csv as public spots owned by a founder account (idempotent).'
  task import: :environment do
    owner = User.find_by(email: 'scott@spot2fish.com') ||
            User.find_by(email: 'scottmascio@gmail.com')
    abort 'No founder account found (scott@spot2fish.com / scottmascio@gmail.com).' if owner.nil?

    path = Rails.root.join('db/data/us_fishing_spots.csv')
    created = updated = 0

    CSV.foreach(path, headers: true) do |row|
      name = row['Name'].to_s.strip
      next if name.blank?

      seed_key = "us-spot-#{name.parameterize}"
      spot = Spot.find_or_initialize_by(seed_key: seed_key)
      spot.new_record? ? created += 1 : updated += 1

      spot.assign_attributes(
        name: name,
        text: row['Description'].to_s.strip.presence,
        lat: row['Latitude'],
        long: row['Longitude'],
        visibility: :public_spot,
        verified: true
      )
      spot.save!
      UserSpot.find_or_create_by!(user: owner, spot: spot)
    end

    puts "US fishing spots import: #{created} created, #{updated} updated (owner #{owner.email})."
  end
end
