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

  desc 'Expand two-letter US state codes ("FL") into full names ("Florida") so directory ' \
       'and hub groupings merge (idempotent). Bumps updated_at to bust public page caches.'
  task normalize_states: :environment do
    # Raw SQL: `where(state: codes)` would itself be normalized to full names.
    scope = Spot.where("state ~ '^[A-Za-z]{2}$'")
    total = scope.count
    puts "Normalizing #{total} spot(s) with two-letter state codes…"

    updated = skipped = 0
    scope.find_each.with_index do |spot, index|
      code = spot.state
      full = UsStates.expand(code)
      if full == code
        skipped += 1
        puts "  [#{index + 1}/#{total}] #{spot.id} skipped (#{code.inspect} is not a US code)"
        next
      end

      # update_columns skips callbacks (no geocode/moderation churn); bump
      # updated_at so the /fishing-spots fragment cache busts.
      spot.update_columns(state: full, updated_at: Time.current)
      updated += 1
      puts "  [#{index + 1}/#{total}] #{spot.id} #{code.inspect} -> #{full.inspect}"
    end

    puts "Done: #{updated} updated, #{skipped} skipped."
  end

  desc 'Rename legacy imported spots still called "A Great Public Spot2fish" after their ' \
       'geocoded city, regenerating the generic slug (idempotent). ' \
       'Run spots:backfill_locations first so every spot has a city.'
  task rename_generic_imports: :environment do
    generic_name = 'A Great Public Spot2fish'
    scope = Spot.where(name: generic_name)
    total = scope.count
    puts "Renaming #{total} spot(s) named #{generic_name.inspect}…"

    renamed = skipped = 0
    scope.find_each.with_index do |spot, index|
      # City alone: slugs ("toronto-ontario") and location_label already carry the
      # state, and Sluggable assumes the name doesn't repeat it.
      place = spot.city.presence || spot.state.presence || spot.country.presence
      if place.blank?
        skipped += 1
        puts "  [#{index + 1}/#{total}] #{spot.id} skipped (no geocoded location)"
        next
      end

      spot.update_column(:name, place)
      if spot.public_spot? && spot.slug&.start_with?(generic_name.parameterize)
        spot.update_column(:slug, nil)
        spot.ensure_slug!
      end
      renamed += 1
      puts "  [#{index + 1}/#{total}] #{spot.id} -> #{spot.name.inspect}#{" (/#{spot.slug})" if spot.slug.present?}"
    end

    puts "Done: #{renamed} renamed, #{skipped} skipped."
  end
end
