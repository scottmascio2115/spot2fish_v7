# frozen_string_literal: true

# Seed data for the CI end-to-end job (.github/workflows/ci.yml, job `e2e`).
# Run with `bin/rails runner e2e/ci_seed.rb` AFTER `rake smoke_test:setup`, against
# the throwaway CI database only. It gives the read-only Playwright suite something
# to render so its data-dependent tests run instead of self-skipping:
#
#   * the onboarding tour is recorded as completed for the smoke account (its modal
#     overlay would otherwise intercept every click on the feed);
#   * one ordinary angler exists, so the Anglers directory has a profile to open;
#   * that angler holds a trophy (a catch with a photo, length and weight).
#
# Nothing here calls an external service: the photo is a committed house asset
# flagged `skip_photo_moderation`, and the catch has no spot (so no geocoding).
abort 'e2e/ci_seed.rb only runs in the test environment.' unless Rails.env.test?

smoke = User.smoke_accounts.first or abort('Run `rake smoke_test:setup` first.')

AbrahamHistory.find_or_create_by!(creator_id: smoke.id, controller_name: 'feed',
                                  action_name: 'index', tour_name: 'skipper_intro')

angler = User.find_or_initialize_by(email: 'e2e-angler@example.test')
if angler.new_record?
  angler.password = angler.password_confirmation = SecureRandom.hex(16)
  angler.agreed_to_terms = true
  angler.display_name = 'E2E Angler'
  angler.skip_confirmation!
  angler.save!
end

fish = Fish.find_or_create_by!(name: 'Largemouth Bass') { |f| f.water_type = 'freshwater' }

unless angler.catches.exists?(fish: fish)
  trophy_catch = angler.catches.new(fish: fish, caught_at: 1.day.ago, weight: 4.2, length: 18.5, public: true)
  trophy_catch.skip_photo_moderation = true
  trophy_catch.photo.attach(io: Rails.root.join('app/assets/images/avatars/default-01.png').open,
                            filename: 'e2e-catch.png', content_type: 'image/png')
  trophy_catch.save!
end

puts "E2E seed ready: tour completed for #{smoke.email}, 1 angler, #{Trophy.count} trophies."
