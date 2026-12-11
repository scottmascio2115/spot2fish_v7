# frozen_string_literal: true

# Seed for the post-deploy gate's test rig (script/post_deploy_check_test.rb):
# one publicly listed spot, so the public directory has a spot page to link to.
# Run with `bin/rails runner` against the rig's throwaway database only.
#
# The spot already has its city and state, so no geocoding job is enqueued and
# nothing outside the machine is contacted.
abort 'Refusing to seed: this database already has users.' if User.exists?

Spot.find_or_create_by!(name: 'Gate Check Pier') do |spot|
  spot.lat = 27.7634
  spot.long = -82.6403
  spot.city = 'St. Petersburg'
  spot.state = 'Florida'
  spot.country = 'United States'
  spot.visibility = :public_spot
end

puts "Seeded #{Spot.publicly_listed.count} public spot(s)."
