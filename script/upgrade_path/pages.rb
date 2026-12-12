# frozen_string_literal: true

# Last step of bin/ci-upgrade-path: the app, booted in production mode on the
# database the release command has just migrated, serves real pages from the
# rows that were written against the OLD schema (script/upgrade_path/seed.sql).
#
#   UPGRADE_PATH_PASSWORD=... bundle exec rails runner script/upgrade_path/pages.rb
#
# Requests go through the whole Rack stack (SSL redirect, Rack::Attack, CSRF
# protection, Devise) with an integration session; sign-in is the real form
# post. Nothing here stubs or bypasses anything. It also makes the writes that
# need the new columns and tables: a failed and a successful sign-in
# (users.failed_attempts), a new trip (trips.creator_id, the constrained join
# tables), a repeat join row the new unique index must refuse, and a job
# enqueued to Solid Queue.

module UpgradePathPages
  class Failure < StandardError; end

  PASSWORD = ENV.fetch('UPGRADE_PATH_PASSWORD')

  SIGNED_OUT = {
    '/' => 'Spot2Fish',
    '/users/sign_in' => nil,
    '/up' => nil,
    '/faq' => nil,
    '/fish' => 'Largemouth Bass',
    '/fishing-spots' => 'Example Pier',
    '/fishing-spots/example-pier-st-petersburg-florida' => 'Example Pier',
    # a public spot that carried a legacy two-letter state code ("CA"): its
    # page keeps its URL, and it is now listed under its state's hub
    '/fishing-spots/public-dock-san-diego-ca' => 'Public Dock',
    '/fishing-spots/state/california' => 'Public Dock',
    '/fishing-spots/state/florida' => 'Example Pier',
    '/fishing-spots/map' => nil,
    '/sitemap.xml' => 'example-pier-st-petersburg-florida'
  }.freeze

  # As user 2, who owns spots, trips, catches, a trophy, posts and a chat.
  SIGNED_IN = {
    '/feed' => nil,
    '/feed?type=posts' => nil,
    '/discover' => nil,
    '/spots' => 'Secret Cove',
    '/spots/1' => 'Example Pier',
    '/spots/2' => 'Secret Cove',           # was legacy state code "FL"
    '/spots/3' => 'Shared Jetty',          # shared with this user, was legacy code "tx"
    '/spots/7' => 'Imported Spot',         # never geocoded
    '/spots/8' => 'Shared Honey Hole',     # 5,200 duplicate owner rows were removed
    '/trips' => 'Crew weekend',
    '/trips/1' => 'Solo dawn patrol',
    '/trips/2' => 'Crew weekend',          # several members; duplicates were removed
    '/trips/5' => 'One member left',       # an orphaned member row was removed
    '/trips/7' => 'Old trip, deleted spot',
    '/trips/new' => nil,
    '/catches' => 'Largemouth Bass',
    '/catches/1' => 'Largemouth Bass',
    '/catches/2' => 'Snook',               # private, holds a trophy
    '/catches/4' => 'Northern Pike',       # no spot, no measurements, public NULL
    '/trophies' => nil,
    '/trophies/1' => nil,
    '/posts/1' => 'First light on the flats',
    '/profiles' => nil,
    '/profiles/2' => 'Reel Deal',
    '/profiles/3' => 'Tide Chaser',
    '/profiles/2/followers' => nil,
    '/profiles/2/following' => nil,
    '/me/edit' => nil,
    '/menu' => nil,
    '/ai/fishing_guide' => nil
  }.freeze

  ADMIN = %w[/admin /admin/ai_usage /admin/engagement /admin/funnel /admin/growth /admin/top_users
             /admin/new_users /admin/last_logged_in /admin/messages /admin/email_prospects /admin/reports].freeze

  module_function

  def run
    signed_out
    lockable
    angler = sign_in('angler@example.test')
    SIGNED_IN.each { |path, text| page(angler, path, text) }
    create_trip(angler)
    admin = sign_in('admin@example.test')
    ADMIN.each { |path| page(admin, path, nil) }
    page(angler, '/admin', nil, status: 302) # the admin gate still holds
    constraints_hold
    queue_accepts_jobs
    puts "ok: #{SIGNED_OUT.size + SIGNED_IN.size + ADMIN.size} pages served from the migrated database"
  end

  def session
    ActionDispatch::Integration::Session.new(Rails.application).tap(&:https!)
  end

  def page(browser, path, text, status: 200)
    browser.get(path)
    unless browser.response.status == status
      raise Failure, "GET #{path} answered #{browser.response.status}, expected #{status}"
    end

    # Case-insensitive: some views capitalise names for display.
    shown = text.nil? || browser.response.body.downcase.include?(text.downcase)
    raise Failure, "GET #{path} does not show #{text.inspect}" unless shown

    puts "  ok   #{status} #{path}"
  end

  def signed_out
    browser = session
    SIGNED_OUT.each { |path, text| page(browser, path, text) }
    page(browser, '/feed', nil, status: 302)
    page(browser, '/spots/2', nil, status: 302)
  end

  def form_token(browser, path)
    browser.get(path)
    browser.response.body[/name="authenticity_token" value="([^"]+)"/, 1] ||
      raise(Failure, "no CSRF token in the form at #{path}")
  end

  def post_sign_in(browser, email, password)
    token = form_token(browser, '/users/sign_in')
    browser.post('/users/sign_in', params: { authenticity_token: token, user: { email:, password: } })
  end

  def sign_in(email)
    browser = session
    post_sign_in(browser, email, PASSWORD)
    raise Failure, "sign-in as #{email} answered #{browser.response.status}" unless browser.response.redirect?

    browser.follow_redirect!
    browser.follow_redirect! while browser.response.redirect?
    unless browser.response.status == 200
      raise Failure,
            "sign-in as #{email} did not end on a page (#{browser.response.status})"
    end
    raise Failure, "sign-in as #{email} did not sign in" unless browser.request.env['warden'].authenticated?(:user)

    puts "  ok   signed in as #{email}"
    browser
  end

  # Devise :lockable reads and writes the columns the release added.
  def lockable
    post_sign_in(session, 'crew@example.test', 'not the password')
    attempts = User.where(email: 'crew@example.test').pick(:failed_attempts)
    raise Failure, "a failed sign-in left failed_attempts at #{attempts.inspect}, expected 1" unless attempts == 1

    puts '  ok   a failed sign-in is counted in users.failed_attempts'
  end

  def create_trip(browser)
    token = form_token(browser, '/trips/new')
    browser.post('/trips', params: { authenticity_token: token,
                                     trip: { name: 'Made after the upgrade', start_date: 2.days.from_now.to_date,
                                             end_date: 3.days.from_now.to_date,
                                             spots_attributes: { '0' => { id: '1' } } } })
    trip = Trip.find_by(name: 'Made after the upgrade')
    raise Failure, "creating a trip answered #{browser.response.status} and saved nothing" unless trip
    raise Failure, 'the new trip has no creator' unless trip.creator_id == 2
    raise Failure, 'the new trip is missing its member or its spot' unless trip.user_ids == [2] && trip.spot_ids == [1]

    page(browser, "/trips/#{trip.id}", 'Made after the upgrade')
    puts '  ok   a trip created through the form has its creator, member and spot'
  end

  # The constraints are really in force: the rows the release removed cannot come back.
  REFUSED_WRITES = {
    'a duplicate trip member' => 'INSERT INTO trip_users (trip_id, user_id) VALUES (2, 2)',
    'a duplicate trip spot' => 'INSERT INTO spot_trips (spot_id, trip_id) VALUES (1, 1)',
    'a duplicate spot owner' =>
      'INSERT INTO user_spots (spot_id, user_id, created_at, updated_at) VALUES (1, 2, now(), now())',
    'a trip member without a user' => 'INSERT INTO trip_users (trip_id, user_id) VALUES (2, NULL)',
    'a trip spot pointing at no spot' => 'INSERT INTO spot_trips (spot_id, trip_id) VALUES (424242, 2)',
    'a duplicate email prospect' =>
      "INSERT INTO email_prospects (email, created_at, updated_at) VALUES ('single@example.test', now(), now())",
    'an email prospect with no address' =>
      'INSERT INTO email_prospects (email, created_at, updated_at) VALUES (NULL, now(), now())'
  }.freeze

  def constraints_hold
    REFUSED_WRITES.each do |what, sql|
      refused = begin
        ActiveRecord::Base.transaction(requires_new: true) { ActiveRecord::Base.connection.execute(sql) }
        false
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::NotNullViolation, ActiveRecord::InvalidForeignKey
        true
      end
      raise Failure, "the database accepted #{what}" unless refused

      puts "  ok   the database refuses #{what}"
    end
  end

  def queue_accepts_jobs
    unless ActiveJob::Base.queue_adapter_name == 'solid_queue'
      raise Failure,
            "queue adapter is #{ActiveJob::Base.queue_adapter_name}"
    end

    before = SolidQueue::Job.count
    QueueSmokeJob.perform_later
    raise Failure, 'the job was not stored in solid_queue_jobs' unless SolidQueue::Job.count == before + 1

    puts '  ok   a job is stored in the Solid Queue tables the release created'
  end
end

begin
  UpgradePathPages.run
rescue UpgradePathPages::Failure => e
  warn "\nFAILED: #{e.message}"
  $stdout.flush
  # Not `exit`: inside `rails runner` that is reported as an error of its own.
  exit!(1)
end
