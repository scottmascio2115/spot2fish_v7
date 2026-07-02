# frozen_string_literal: true

namespace :spots do
  desc 'Generate SEO slugs for public spots that lack one (idempotent). ' \
       'Run after spots:backfill_locations so slugs include city/state.'
  task backfill_slugs: :environment do
    scope = Spot.public_spots.where(slug: [nil, ''])
    total = scope.count
    puts "Slugging #{total} public spot(s) missing a slug…"

    scope.find_each.with_index do |spot, index|
      spot.ensure_slug!
      puts "  [#{index + 1}/#{total}] #{spot.id} -> #{spot.slug}"
    end

    puts 'Done.'
  end
end
