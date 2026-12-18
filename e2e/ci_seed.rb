# frozen_string_literal: true

# Seed data for the CI end-to-end job (.github/workflows/ci.yml, job `e2e`).
# Run with `bin/rails runner e2e/ci_seed.rb` AFTER `rake smoke_test:setup`, against
# the throwaway CI database only. It gives the read-only Playwright suite something
# to render so its data-dependent tests run instead of self-skipping:
#
#   * one ordinary angler exists, so the Anglers directory has a profile to open;
#   * that angler holds a trophy (a catch with a photo, length and weight);
#   * one publicly listed spot exists, so /fishing-spots links to a spot page;
#   * Walleye exists, so /fish/walleye (and its winter section) renders.
#
# The smoke account's onboarding tour is deliberately NOT marked completed here:
# production's smoke account has no such row either, and the app must not show
# the tour (a click-intercepting overlay) to a smoke account on its own
# (ApplicationHelper#show_onboarding_tour?). Seeding it away would hide a
# regression that only the production run would then hit.
#
# Nothing here calls an external service: the photo is a committed house asset
# flagged `skip_photo_moderation`, the catch has no spot, and the public spot
# already has its city and state (so no geocoding job is enqueued).
abort 'e2e/ci_seed.rb only runs in the test environment.' unless Rails.env.test?

smoke = User.smoke_accounts.first or abort('Run `rake smoke_test:setup` first.')

angler = User.find_or_initialize_by(email: 'e2e-angler@example.test')
if angler.new_record?
  angler.password = angler.password_confirmation = SecureRandom.hex(16)
  angler.agreed_to_terms = true
  angler.display_name = 'E2E Angler'
  angler.skip_confirmation!
  angler.save!
end

fish = Fish.find_or_create_by!(name: 'Largemouth Bass') { |f| f.water_type = 'freshwater' }

# The species page e2e/pages.spec.ts opens for its winter section (S2F-086);
# production has it from db/data/fish_species.yml.
Fish.find_or_create_by!(name: 'Walleye') { |f| f.water_type = 'freshwater' }

unless angler.catches.exists?(fish: fish)
  trophy_catch = angler.catches.new(fish: fish, caught_at: 1.day.ago, weight: 4.2, length: 18.5, public: true)
  trophy_catch.skip_photo_moderation = true
  trophy_catch.photo.attach(io: Rails.root.join('app/assets/images/avatars/default-01.png').open,
                            filename: 'e2e-catch.png', content_type: 'image/png')
  trophy_catch.save!
end

Spot.find_or_create_by!(name: 'E2E Public Pier') do |spot|
  spot.lat = 27.7634
  spot.long = -82.6403
  spot.city = 'St. Petersburg'
  spot.state = 'Florida'
  spot.country = 'United States'
  spot.visibility = :public_spot
end

puts "E2E seed ready for #{smoke.email}: 1 angler, #{Trophy.count} trophies, " \
     "#{Spot.publicly_listed.count} public spot(s)."
