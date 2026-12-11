# frozen_string_literal: true

# QA fixtures: a small, fixed cast of records that agents (QA, visual review,
# Playwright, manual checks) can log in as and assert against. Loaded at the end
# of db/seeds.rb and idempotent: every record is found by email, seed_key or
# name before it is created, so `bin/rails db:seed` can run any number of times.
#
# All passwords are "password". Every spot carries a city, so no geocoding call
# is made. Documented in .claude/skills/run-app/SKILL.md (keep the two in step).
puts "\n== Seeding QA fixtures =="

qa_user = lambda do |email, display_name, admin: false|
  User.find_or_initialize_by(email: email).tap do |user|
    if user.new_record?
      user.password = user.password_confirmation = 'password'
      user.agreed_to_terms = true
      user.birthdate = 30.years.ago.to_date
      user.skip_confirmation!
    end
    user.assign_attributes(display_name: display_name, admin: admin)
    user.save!
    # The onboarding tour's overlay swallows clicks on the feed; mark it seen.
    AbrahamHistory.find_or_create_by!(creator_id: user.id, controller_name: 'feed',
                                      action_name: 'index', tour_name: 'skipper_intro')
  end
end

angler = qa_user.call('qa-angler@spot2fish.test', 'QA Angler')
friend = qa_user.call('qa-friend@spot2fish.test', 'QA Friend')
qa_user.call('qa-admin@spot2fish.test', 'QA Admin', admin: true)

angler.follow(friend) unless angler.following?(friend)
friend.follow(angler) unless friend.following?(angler)

qa_spot = lambda do |owner, key, attrs|
  Spot.find_by(seed_key: key) || Spot.create!(attrs.merge(seed_key: key, country: 'United States')).tap do |spot|
    owner.spots << spot
  end
end

private_spot = qa_spot.call(angler, 'qa:private', name: 'QA Private Honey Hole', lat: 27.950612, long: -82.457218,
                                                  city: 'Tampa', state: 'Florida', visibility: :private_spot,
                                                  saltwater: true)
shared_spot = qa_spot.call(angler, 'qa:shared', name: 'QA Shared Creek', lat: 28.538336, long: -81.379234,
                                                city: 'Orlando', state: 'Florida', visibility: :shared,
                                                freshwater: true)
shared_spot.update!(shared_user_ids: [friend.id]) unless shared_spot.shared_user_ids.include?(friend.id)
public_spot = qa_spot.call(angler, 'qa:public', name: 'QA Public Pier', lat: 27.770615, long: -82.679283,
                                                city: 'St. Petersburg', state: 'Florida', visibility: :public_spot,
                                                saltwater: true)

bass = Fish.find_or_create_by!(name: 'Largemouth Bass') { |f| f.water_type = 'freshwater' }
unless angler.catches.exists?(notes: 'qa:public-catch')
  angler.catches.create!(spot: public_spot, fish: bass, weight: 5.5, length: 21.0, bait_used: 'Plastic worm',
                         caught_at: 2.days.ago, public: true, notes: 'qa:public-catch')
end
unless angler.catches.exists?(notes: 'qa:private-catch')
  angler.catches.create!(spot: private_spot, fish: bass, weight: 2.1, length: 14.0, bait_used: 'Crankbait',
                         caught_at: 5.days.ago, public: false, notes: 'qa:private-catch')
end

trip = Trip.find_or_create_by!(name: 'QA Weekend Trip') do |t|
  t.start_date = 7.days.from_now.beginning_of_day
  t.end_date = 9.days.from_now.beginning_of_day
  t.creator = angler
end
[angler, friend].each { |u| trip.users << u unless trip.users.include?(u) }
[public_spot, shared_spot].each { |s| trip.spots << s unless trip.spots.include?(s) }

post = Post.find_by(seed_key: 'qa:post') ||
       angler.posts.create!(body: 'QA post: redfish tailing on the flats this morning.', seed_key: 'qa:post')
post.comments.find_or_create_by!(user: friend, body: 'QA comment: nice work!')

reported = Post.find_by(seed_key: 'qa:reported-post') ||
           friend.posts.create!(body: 'QA reported post (hidden until an admin reviews it).',
                                seed_key: 'qa:reported-post')
Report.find_or_create_by!(user: angler, reportable: reported) { |r| r.reason = 'QA fixture report' }

puts '  QA users: qa-angler / qa-friend / qa-admin @spot2fish.test (password "password")'
