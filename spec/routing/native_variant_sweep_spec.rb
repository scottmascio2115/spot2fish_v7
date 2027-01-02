# frozen_string_literal: true

require 'rails_helper'

# Every page the iOS app can open, rendered in the app variant.
#
# The other route sweeps in spec/routing/ load pages with the web user agent, so
# a view, partial or helper that raises only under `application.html+app.erb`,
# `public.html+app.erb` or a `*.html+app.erb` override would pass them all.
# Here every GET route is requested with the Turbo Native user agent, signed in
# as an angler who owns the records (admin pages as an admin), and must answer
# 2xx or 3xx. A 200 HTML page in the application or public layout must also
# carry the native body marker and none of the web chrome.
#
# The completeness example fails when a GET route is missing from `pages` (or
# `NOT_SWEPT`), or when either names a route that no longer exists.
RSpec.describe 'Every app page under the iOS app user agent', :route_sweep, type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # 'controller#action' => block returning the paths to request (run in the
  # example, so it can use the records below).
  pages = {
    'feed#index' => lambda {
      [feed_path, feed_path(type: 'posts'), feed_path(type: 'my_spots'), feed_path(type: 'catches'),
       feed_path(type: 'videos'), feed_path(type: 'public_spots')]
    },
    'discover#index' => -> { [discover_path] },
    'spots#index' => -> { [spots_path, spots_path(tab: 'public'), spots_path(tab: 'public', q: 'honey')] },
    'spots#show' => -> { [spot_path(honey_hole), spot_path(private_spot)] },
    'spots#new' => -> { [new_spot_path] },
    'spots#edit' => -> { [edit_spot_path(honey_hole), edit_spot_path(private_spot)] },
    'catches#index' => -> { [catches_path] },
    'catches#show' => -> { [catch_path(public_catch), catch_path(private_catch)] },
    'catch_shares#show' => -> { [catch_share_path(CatchShare.token_for(public_catch))] },
    'catch_shares#photo' => lambda {
      attach_screened_photo(public_catch)
      [catch_share_photo_path(CatchShare.token_for(public_catch))]
    },
    'catches#new' => -> { [new_catch_path, new_season_catch_path] },
    # The full page for the year of the owner's catches, the short one for the other.
    'season_reviews#show' => lambda {
      create(:catch, user: owner, fish: species, spot: private_spot)
      [season_review_path(Date.current.year), season_review_path(Date.current.year - 1)]
    },
    'my_baits#show' => lambda {
      create_list(:catch, 3, user: owner, fish: species, spot: private_spot, bait_used: 'Worm')
      [my_baits_path]
    },
    'catches#edit' => -> { [edit_catch_path(public_catch)] },
    'bite_mode#show' => -> { [bite_catches_path(spot_id: private_spot.id), bite_catches_path(spot_id: honey_hole.id)] },
    'trips#index' => -> { [trips_path] },
    'trips#show' => -> { [trip_path(owner_trip)] },
    'trips#forecast' => -> { [forecast_trip_path(owner_trip)] },
    'trips#new' => -> { [new_trip_path] },
    'trophies#index' => -> { [trophies_path] },
    'trophies#show' => -> { [trophy_path(trophy)] },
    'posts#show' => -> { [post_path(owner_post)] },
    'comments#index' => lambda {
      [spot_comments_path(honey_hole), spot_comments_path(private_spot), post_comments_path(owner_post),
       trophy_comments_path(trophy)]
    },
    'profiles#index' => -> { [profiles_path, profiles_path(q: 'Owner')] },
    'profiles#show' => lambda {
      [profile_path(owner), profile_path(owner, type: 'spots'), profile_path(owner, type: 'catches'),
       profile_path(owner, type: 'posts')]
    },
    'profiles#followers' => -> { [followers_profile_path(owner)] },
    'profiles#following' => -> { [following_profile_path(owner)] },
    'profiles#edit' => -> { [edit_my_profile_path] },
    'menu#show' => -> { [menu_path] },
    'ai#chat_index' => -> { [ai_fishing_guide_path] },
    'home#index' => -> { [root_path] },
    'home#terms_and_conditions' => -> { ['/terms-and-conditions'] },
    'home#privacy_policy' => -> { ['/privacy-policy'] },
    'home#email_enroll' => -> { [email_enroll_path] },
    'unsubscribes#show' => -> { [unsubscribe_path(token: owner.generate_token_for(:unsubscribe), type: 'winback')] },
    'public_spots#index' => -> { [public_spots_path, public_spots_path(q: 'honey')] },
    'public_spots#map' => -> { [public_spots_map_path] },
    'public_spots#map_data' => -> { [public_spots_map_data_path] },
    'public_spots#state' => -> { [public_spots_state_path('florida')] },
    'public_spots#city' => -> { [public_spots_city_path('florida', 'tampa')] },
    'public_spots#show' => -> { [public_spot_path(honey_hole.slug)] },
    'fish#index' => -> { [fish_index_path] },
    'fish#show' => -> { [fish_page_path(species.slug)] },
    'marketing#fishing_spot_finder' => -> { [fishing_spot_finder_path] },
    'marketing#faq' => -> { [faq_path] },
    'marketing#best_times_to_fish' => -> { [best_times_to_fish_path] },
    'agentic_flows#show' => -> { [agentic_flow_path] },
    'blog#index' => -> { [blog_path] },
    'blog#path' => -> { BlogPath.published.map { |path| blog_learning_path_path(path.slug) } },
    'blog#show' => -> { BlogPost.published.map { |post| blog_post_path(post.slug) } },
    'career_change#index' => -> { [career_change_path] },
    'career_change#show' => -> { CareerChangeEntry.all.map { |entry| career_change_entry_path(entry.slug) } },
    'sitemap#index' => -> { ['/sitemap.xml'] },
    'revisions#show' => -> { [app_revision_path] },
    'readiness#show' => -> { [app_readiness_path] },
    'configurations#ios_v1' => -> { [configurations_ios_v1_path] },
    'well_known#aasa' => -> { ['/.well-known/apple-app-site-association'] },
    # Signed-out-only Devise pages, requested signed in: a redirect is the answer.
    'users/sessions#new' => -> { [new_user_session_path] },
    'users/registrations#new' => -> { [new_user_registration_path] },
    'users/registrations#edit' => -> { [edit_user_registration_path] },
    'users/registrations#cancel' => -> { [cancel_user_registration_path] },
    'users/passwords#new' => -> { [new_user_password_path] },
    'users/passwords#edit' => -> { [edit_user_password_path(reset_password_token: 'x')] },
    'users/confirmations#new' => -> { [new_user_confirmation_path] },
    'users/confirmations#show' => -> { [user_confirmation_path(confirmation_token: 'x')] },
    # Requested as an admin (see `requester`).
    'admin/dashboard#index' => -> { [admin_root_path] },
    'admin/dashboard#top_users' => -> { [admin_top_users_path] },
    'admin/dashboard#new_users' => -> { [admin_new_users_path] },
    'admin/dashboard#last_logged_in' => -> { [admin_last_logged_in_path] },
    'admin/dashboard#messages' => -> { [admin_messages_path] },
    'admin/analytics#ai_usage' => -> { [admin_ai_usage_path] },
    'admin/analytics#engagement' => -> { [admin_engagement_path] },
    'admin/analytics#funnel' => -> { [admin_funnel_path] },
    'admin/analytics#growth' => -> { [admin_growth_path] },
    'admin/email_prospects#index' => -> { [admin_email_prospects_path] },
    'admin/reports#index' => -> { [admin_reports_path] }
  }

  # GET routes that cannot be requested meaningfully. Keep this short.
  not_swept = {
    'admin/sentry_tests#show' => 'raises on purpose for admins; everyone else is refused by the admin gate'
  }

  # Pages the chrome rule does not apply to, each with its reason.
  no_chrome_check = {
    'home#index' => 'home layout: no nav at all, no +app variant',
    'home#terms_and_conditions' => 'home layout: no nav at all, no +app variant',
    'home#privacy_policy' => 'home layout: no nav at all, no +app variant',
    'home#email_enroll' => 'home layout: no nav at all, no +app variant',
    'unsubscribes#show' => 'home layout: no nav at all, no +app variant',
    'sitemap#index' => 'XML, not a page',
    'public_spots#map_data' => 'JSON, not a page',
    'revisions#show' => 'plain text/JSON health endpoint, not a page',
    'readiness#show' => 'JSON health endpoint, not a page',
    'configurations#ios_v1' => 'JSON path configuration for the shell, not a page',
    'well_known#aasa' => 'JSON apple-app-site-association, not a page',
    'trips#forecast' => 'turbo-frame fragment rendered with layout: false, not a page'
  }.merge(
    pages.keys.select { |key| key.start_with?('admin/') }.index_with do
      'admin layout has no +app variant and renders layouts/nav_bar by design today'
    end
  )

  # 'controller#action' => 'what breaks, seen YYYY-MM-DD'. Each entry must still
  # fail under the native UA and still succeed under the web UA.
  known_native_failures = {}

  let(:native_ua) { CsrfProbe::Sweep::NATIVE_UA }
  let(:owner)   { create(:user, display_name: 'Owner Olive') }
  let(:admin)   { create(:user, :admin, display_name: 'Admin Ada') }
  let(:species) { create(:fish, name: 'Sweepfish') }

  let!(:private_spot) { create(:spot, users: [owner], name: 'Privatehole', lat: 27.123456, long: -82.654321) }
  let!(:honey_hole) do
    create(:spot, :public, users: [owner], name: 'Honeyhole', city: 'Tampa', state: 'Florida',
                           lat: 28.234567, long: -81.765432)
  end
  let!(:public_catch) { create(:catch, :public, :with_photo, user: owner, fish: species, spot: private_spot) }
  let!(:private_catch) { create(:catch, user: owner, fish: species, spot: honey_hole) }
  let!(:owner_post)    { create(:post, user: owner, body: 'Owner post body') }
  let!(:owner_trip) do
    # Starts tomorrow, so its forecast frame is in the :soon window and renders.
    # One spot only: trips#show with two or more spots raises a prosopite N+1
    # (spots/_spot per spot) under the web user agent too, so it is not a
    # native-only failure and does not belong in known_native_failures; it is
    # recorded on card S2F-132 for its own fix.
    tomorrow = (Date.current + 1).to_time(:utc)
    create(:trip, name: 'Ownerstrip', users: [owner], creator: owner,
                  start_date: tomorrow + 8.hours, end_date: tomorrow + 17.hours).tap do |trip|
      trip.spots << private_spot
    end
  end
  let(:trophy) { Trophy.find_by!(catch: public_catch) }

  # Dated records (catches, reports, posts) are created with the clock still.
  around { |example| freeze_time { example.run } }

  before do
    allow(NwsForecast).to receive(:for).and_return(NwsForecast::Result.new(status: :ok, periods: []))
    create(:comment, commentable: honey_hole, user: owner, body: 'Great spot')
    create(:spot_report, user: owner, spot: honey_hole, note: 'Biting early', ice_thickness_in: 5)
  end

  def requester(key)
    key.start_with?('admin/') ? admin : owner
  end

  def native_get(path)
    get path, headers: { 'User-Agent' => native_ua }
  end

  # Request specs re-raise unrescued exceptions (show_exceptions = :rescuable in
  # config/environments/test.rb) instead of answering 500, and a page that breaks
  # only in the app usually breaks by raising (template error, prosopite N+1).
  # Count a raise as the 500 production would answer.
  def native_status(path)
    native_get(path)
    response.status
  rescue StandardError
    500
  end

  # Devise's sign_in in a request spec only lasts until a request writes the
  # session back, and a request that raised never did, so sign in again before
  # each request that must run as the requester.
  def signed_in_get(key, path)
    sign_in requester(key)
    get path
  end

  def expect_still_signed_in(key, path)
    expect(response.location.to_s).not_to(start_with(new_user_session_url),
                                          "#{key}: GET #{path} sent the requester to sign in (session or terms lost)")
  end

  def html_page?
    response.status == 200 && response.media_type == 'text/html'
  end

  def expect_native_page(key, path, check_chrome:)
    native_get(path)

    expect(response.status).to be_between(200, 399), "#{key}: GET #{path} answered #{response.status} in the app"
    expect_still_signed_in(key, path)
    expect_app_layout(key, path) if check_chrome && html_page?
  end

  def expect_app_layout(key, path)
    body = response.body
    expect(body).to match(/<body[^>]*class="[^"]*\bhotwire-native\b/),
                    "#{key}: GET #{path} has no hotwire-native body class in the app"
    chrome = [/class="[^"]*\bm3-app-bar\b/, /\bm3-public-nav\b/, /\bm3-public-footer\b/]
             .filter_map { |marker| marker.source if body.match?(marker) }
    expect(chrome).to be_empty, "#{key}: GET #{path} shows web chrome #{chrome} in the app"
  end

  describe 'signed in as the angler who owns the records' do
    pages.each do |key, block|
      next if known_native_failures.key?(key)

      it "#{key} renders under the iOS app user agent" do
        sign_in requester(key)
        paths = instance_exec(&block)

        expect(paths).not_to be_empty, "#{key}: no path to request"
        paths.each { |path| expect_native_page(key, path, check_chrome: !no_chrome_check.key?(key)) }
      end
    end

    known_native_failures.each do |key, what_breaks|
      it "#{key} is a known native-only failure" do
        sign_in requester(key)
        paths = instance_exec(&pages.fetch(key))

        native_statuses = paths.map do |path|
          sign_in requester(key)
          native_status(path)
        end
        expect(native_statuses).to(be_any { |status| status >= 400 },
                                   "#{key} renders in the app now (was: #{what_breaks}); " \
                                   'remove it from known_native_failures')

        paths.each do |path|
          signed_in_get(key, path)
          expect(response.status).to be_between(200, 399), "#{key}: GET #{path} also fails on the web"
          expect_still_signed_in(key, path)
        end
      end
    end
  end

  describe 'the sweep itself' do
    it 'really switches to the app variant' do
      sign_in owner

      get feed_path, headers: { 'User-Agent' => native_ua }
      expect(response).to have_http_status(:ok)
      expect(response.body).to match(/<body[^>]*class="[^"]*\bhotwire-native\b/)
      expect(response.body).to include('data-controller="bridge--push-token"')
      expect(response.body).not_to include('class="m3-app-bar"')

      get feed_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('m3-app-bar')
      expect(response.body).not_to include('hotwire-native')
      expect(response.body).not_to include('bridge--push-token')
    end

    it 'covers every GET route of the app', :aggregate_failures do
      get_actions = RouteCoverage.entries.select { |entry| entry.verb == 'GET' }.map(&:key).uniq
                                 .reject { |key| RouteCoverage.framework?(key) }
      listed = pages.keys + not_swept.keys

      missing = get_actions - listed
      expect(missing).to be_empty, "Add to `pages` (or `not_swept` with a reason) in #{__FILE__}: #{missing.join(', ')}"
      stale = listed - get_actions
      expect(stale).to be_empty, "No such GET route, remove from #{__FILE__}: #{stale.join(', ')}"
      expect(pages.keys & not_swept.keys).to be_empty
      expect((no_chrome_check.keys + known_native_failures.keys) - pages.keys).to be_empty
    end
  end
end
