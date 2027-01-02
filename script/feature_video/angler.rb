# frozen_string_literal: true

# The made-up angler in the feature videos: bin/rails runner script/feature_video/angler.rb
# Running it again starts over. Development only.
#
# Scott, 2027-01-02: made-up data in a video has to look realistic and must not
# be offensive in any way. Use this angler, these spots and these baits. What a
# feature needs on top (a trip, a post) goes in your own script, as plain as
# these: no joke names, no double meanings, no real person, business or tribe,
# and no species whose name reads as a rude word to people who don't fish.
raise 'development only' unless Rails.env.development?

angler = User.find_or_initialize_by(email: 'sam.carter@spot2fish.test')
angler.assign_attributes(password: 'password', password_confirmation: 'password', agreed_to_terms: true,
                         birthdate: 35.years.ago.to_date, display_name: 'Sam Carter', admin: false)
angler.skip_confirmation!
angler.save!
AbrahamHistory.find_or_create_by!(creator_id: angler.id, controller_name: 'feed', action_name: 'index',
                                  tour_name: 'skipper_intro')

angler.catches.destroy_all
spots = [['Lily Pad Cove', 40.2, -82.95], ['North Shore Dock', 40.18, -82.94]].map do |name, lat, long|
  Spot.find_by(seed_key: "video:#{name}") ||
    Spot.create!(seed_key: "video:#{name}", name:, lat:, long:, city: 'Westerville', state: 'Ohio',
                 country: 'United States', visibility: :private_spot, freshwater: true)
        .tap { |spot| angler.spots << spot }
end

# Newest first; the last one is a few hours old, so the logbook looks used.
catches = [['Largemouth Bass', 'Green pumpkin worm', 0], ['Largemouth Bass', 'Spinnerbait', 0],
           ['Bluegill', 'Nightcrawler', 1], ['Walleye', 'Jig and minnow', 1],
           ['Largemouth Bass', 'Green pumpkin worm', 0], ['Bluegill', 'Nightcrawler', 1],
           ['Largemouth Bass', 'Green pumpkin worm', 0]]
catches.each_with_index do |(species, bait, spot), i|
  angler.catches.create!(spot: spots[spot], fish: Fish.find_by!(name: species), public: false, bait_used: bait,
                         caught_at: i.zero? ? 5.hours.ago : (i * 4).days.ago)
end

puts "spots: #{spots.map { |spot| "#{spot.name}=#{spot.id}" }.join(', ')}"
