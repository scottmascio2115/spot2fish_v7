# frozen_string_literal: true

# Seeds the database the rollback-safety check runs against. Run it with the
# OLD release's code, on the OLD release's schema, before main's migrations:
#
#   cd <old release checkout> && bundle exec rails runner <this file>
#
# So the data is what production holds at deploy time: rows written by the old
# code, plus, with raw SQL, rows its code no longer writes but its schema still
# holds. `db:migrate` from main then has to cope with all of it unattended, and
# the old code has to keep working on what is left. (The duplicate, orphaned and
# NULL join rows this used to plant are refused by the deployed schema itself
# now; the upgrade path still starts from a schema that allows them.)
#
# Uses only models and columns the old release has. Passwords are throwaway
# values for a throwaway database.

PASSWORD = ENV.fetch('ROLLBACK_SAFETY_PASSWORD')

# Creating a user sends the welcome email. Keep it in memory: this process must
# not open an SMTP connection.
ActionMailer::Base.delivery_method = :test
# Saving a spot starts a geocoding lookup. Point outbound HTTP at a dead local
# proxy so it fails at once instead of leaving the machine.
ENV['http_proxy'] = ENV['https_proxy'] = 'http://127.0.0.1:9'

def user!(email, **attributes)
  User.create!({ email: email, password: PASSWORD, password_confirmation: PASSWORD,
                 agreed_to_terms: true, confirmed_at: Time.current }.merge(attributes))
end

angler = user!('angler@example.test', display_name: 'Rollback Angler')
friend = user!('friend@example.test', display_name: 'Rollback Friend')
user!('admin@example.test', display_name: 'Rollback Admin', admin: true)

leaver = user!('leaver@example.test', display_name: 'Rollback Leaver')

bass = Fish.create!(name: 'Rollback Bass')

spot = Spot.create!(name: 'Legacy private spot', lat: 27.9506, long: -82.4572, user_ids: [angler.id])
public_spot = Spot.create!(name: 'Legacy public spot', lat: 28.5384, long: -81.3789,
                           visibility: :public_spot, user_ids: [friend.id], city: 'Orlando', state: 'Florida')

trip = Trip.create!(name: 'Legacy trip', start_date: Date.new(2026, 7, 1), end_date: Date.new(2026, 7, 3),
                    user_ids: [angler.id])
trip.spots << spot

post = friend.posts.create!(body: 'Legacy post from the old release')
post.comments.create!(user: angler, body: 'Legacy comment')
angler.likes.create!(likeable: post)
angler.catches.create!(fish: bass, spot: spot, caught_at: Time.utc(2026, 7, 2, 12), weight: 4.5, public: true)

# An account that will be deleted through the old code: it owns a spot, is on
# a trip with it, and has posted.
leaver_spot = Spot.create!(name: 'Leaver spot', lat: 26.1224, long: -80.1373, user_ids: [leaver.id])
leaver_trip = Trip.create!(name: 'Leaver trip', start_date: Date.new(2026, 7, 4), end_date: Date.new(2026, 7, 5),
                           user_ids: [leaver.id])
leaver_trip.spots << leaver_spot
leaver.posts.create!(body: 'Post by an account that gets deleted')

EmailProspect.create!(email: 'prospect@example.test')

# Addresses the old Emails field stored for a trip. S2F-074 drops the table, and
# the old code must still delete that trip and that account afterwards. Skipped
# once the deployed release's own schema no longer has the table.
connection = ActiveRecord::Base.connection
if connection.table_exists?('trip_emails')
  [trip, leaver_trip].each do |stored_for|
    connection.execute(ActiveRecord::Base.sanitize_sql(
                         ['INSERT INTO trip_emails (trip_id, email, created_at, updated_at) ' \
                          "VALUES (?, 'guest@example.test', now(), now())", stored_for.id]
                       ))
  end
end

puts "Seeded with #{Rails.version}: #{User.count} users, #{Spot.count} spots, #{Trip.count} trips, " \
     "#{public_spot.name.inspect} public."
