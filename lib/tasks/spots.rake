# frozen_string_literal: true

namespace :spots do
  desc 'Reverse-geocode spots missing a city into city/state/country (idempotent). ' \
       'Throttled to respect Nominatim. SLEEP env var seconds between calls, default 1.'
  task backfill_locations: :environment do
    sleep_seconds = Float(ENV.fetch('SLEEP', 1))
    scope = Spot.where(city: [nil, '']).where.not(lat: nil).where.not(long: nil)
    total = scope.count
    puts "Geocoding #{total} spot(s) missing a city…"

    scope.find_each.with_index do |spot, index|
      spot.reverse_geocode
      spot.save if spot.changed?
      puts "  [#{index + 1}/#{total}] #{spot.id} -> #{spot.location_label.presence || 'no result'}"
      sleep(sleep_seconds)
    end

    puts 'Done.'
  end
end
