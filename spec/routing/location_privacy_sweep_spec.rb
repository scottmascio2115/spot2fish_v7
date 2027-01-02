# frozen_string_literal: true

require 'rails_helper'

# Spot location privacy, checked on every page the app can render.
#
# A small world is built in which one angler (`owner`) has a private spot, a
# spot shared with somebody else, and a public "honey hole", each at exact
# coordinates that appear nowhere else. Then every GET route is requested as
# somebody with no right to those coordinates, and the response is searched for
# them. Nothing has to know which view or serializer might print a coordinate:
# if any page leaks one, the route it leaked through is named in the failure.
#
# The last example fails when a GET route is missing from `pages`, so a new page
# is swept from the day it is added.
RSpec.describe 'Spot location privacy on every page', :route_sweep, type: :request do
  # 'controller#action' => block returning the paths to request (run in the
  # example, so it can use the records below). Several paths per action cover
  # the tabs, filters and searches that change what a page lists.
  pages = {
    'feed#index' => lambda {
      [feed_path, root_path, feed_path(type: 'posts'), feed_path(type: 'my_spots'), feed_path(type: 'catches'),
       feed_path(type: 'videos'), feed_path(type: 'public_spots'),
       feed_path(type: 'public_spots', lat: 28.234567, lng: -81.765432)]
    },
    'discover#index' => -> { [discover_path, discover_path(lat: 28.234567, lng: -81.765432)] },
    'spots#index' => -> { [spots_path, spots_path(tab: 'public'), spots_path(tab: 'public', q: 'honey')] },
    'spots#show' => -> { [spot_path(honey_hole), spot_path(private_spot), spot_path(shared_spot)] },
    'spots#new' => -> { [new_spot_path] },
    'spots#edit' => -> { [edit_spot_path(honey_hole), edit_spot_path(private_spot)] },
    'catches#index' => -> { [catches_path] },
    'catches#show' => -> { [catch_path(public_catch), catch_path(private_catch)] },
    'catch_shares#show' => lambda {
      [public_catch, honey_catch, private_catch].map { |record| catch_share_path(CatchShare.token_for(record)) }
    },
    'catch_shares#photo' => lambda {
      attach_screened_photo(public_catch)
      [catch_share_photo_path(CatchShare.token_for(public_catch))]
    },
    'catches#new' => -> { [new_catch_path, new_season_catch_path] },
    # The viewer's own season; the owner's full page is searched below.
    'season_reviews#show' => lambda {
      create_list(:catch, 3, user: viewer, fish: species)
      [season_review_path(Date.current.year), season_review_path(Date.current.year - 1)]
    },
    # The viewer's own baits; the owner's full page is searched below.
    'my_baits#show' => lambda {
      create_list(:catch, 3, user: viewer, fish: species, bait_used: 'Worm')
      [my_baits_path]
    },
    'catches#edit' => -> { [edit_catch_path(public_catch)] },
    'bite_mode#show' => lambda {
      [bite_catches_path(spot_id: private_spot.id), bite_catches_path(spot_id: honey_hole.id),
       bite_catches_path(spot_id: shared_spot.id)]
    },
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
    'public_spots#show' => -> { [public_spot_path(honey_hole.slug), public_spot_path(verified_pier.slug)] },
    'fish#index' => -> { [fish_index_path] },
    'fish#show' => -> { [fish_page_path(species.slug)] },
    'marketing#fishing_spot_finder' => -> { [fishing_spot_finder_path] },
    'marketing#faq' => -> { [faq_path] },
    'agentic_flows#show' => -> { [agentic_flow_path] },
    'blog#index' => -> { [blog_path] },
    'blog#path' => -> { BlogPath.published.map { |path| blog_learning_path_path(path.slug) } },
    'blog#show' => -> { BlogPost.published.map { |post| blog_post_path(post.slug) } },
    'career_change#index' => -> { [career_change_path] },
    'career_change#show' => -> { CareerChangeEntry.all.map { |entry| career_change_entry_path(entry.slug) } },
    'marketing#best_times_to_fish' => -> { [best_times_to_fish_path] },
    'sitemap#index' => -> { ['/sitemap.xml'] },
    'revisions#show' => -> { [app_revision_path] },
    'readiness#show' => -> { [app_readiness_path] },
    'configurations#ios_v1' => -> { [configurations_ios_v1_path] },
    'well_known#aasa' => -> { ['/.well-known/apple-app-site-association'] },
    'users/sessions#new' => -> { [new_user_session_path] },
    'users/registrations#new' => -> { [new_user_registration_path] },
    'users/registrations#edit' => -> { [edit_user_registration_path] },
    'users/registrations#cancel' => -> { [cancel_user_registration_path] },
    'users/passwords#new' => -> { [new_user_password_path] },
    'users/passwords#edit' => -> { [edit_user_password_path(reset_password_token: 'x')] },
    'users/confirmations#new' => -> { [new_user_confirmation_path] },
    'users/confirmations#show' => -> { [user_confirmation_path(confirmation_token: 'x')] },
    # Admin pages are swept as a non-admin (refused) here; admins moderate
    # content and are allowed to see it.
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
    'admin/reports#index' => -> { [admin_reports_path] },
    'admin/sentry_tests#show' => -> { [admin_sentry_test_path] }
  }

  let(:owner)  { create(:user, display_name: 'Owner Olive') }
  let(:friend) { create(:user, display_name: 'Friend Fay') }
  let(:viewer) { create(:user, display_name: 'Viewer Vic') }
  let(:species) { create(:fish, name: 'Sweepfish') }

  # Exact coordinates no page may show to `viewer` or to a guest. Each rounds
  # (2 decimals) to something that does not contain the first 3 decimals, so
  # the fuzzed value a stranger is allowed to see never matches.
  let!(:private_spot) do
    create(:spot, users: [owner], name: 'Privatehole', text: 'PRIVATE-SPOT-NOTES', lat: 27.123456, long: -82.654321)
  end
  let!(:shared_spot) do
    spot = create(:spot, :shared, users: [owner], name: 'Sharedhole', text: 'SHARED-SPOT-NOTES',
                                  lat: 26.345678, long: -80.456789)
    create(:spot_share, spot: spot, user: friend)
    spot
  end
  let!(:honey_hole) do
    create(:spot, :public, users: [owner], name: 'Honeyhole', city: 'Tampa', state: 'Florida',
                           lat: 28.234567, long: -81.765432)
  end
  # A verified public spot is a house-curated access point and is exact for
  # everyone: the control that proves the sweep can see a coordinate at all.
  let!(:verified_pier) do
    create(:spot, :public, users: [owner], name: 'Verifiedpier', city: 'Tampa', state: 'Florida', verified: true,
                           lat: 29.456789, long: -83.567891)
  end

  let!(:public_catch) do
    create(:catch, :public, :with_photo, user: owner, fish: species, spot: private_spot, notes: 'PUBLIC-CATCH-NOTES')
  end
  let!(:private_catch) { create(:catch, user: owner, fish: species, spot: honey_hole, notes: 'PRIVATE-CATCH-NOTES') }
  let(:honey_catch) { create(:catch, :public, user: owner, fish: species, spot: honey_hole) }
  let!(:owner_post) { create(:post, user: owner, body: 'OWNER-POST-BODY') }
  let!(:owner_trip) do
    create(:trip, name: 'Ownerstrip', users: [owner], creator: owner).tap do |trip|
      trip.spots << [private_spot, honey_hole]
    end
  end
  let(:trophy) { Trophy.find_by!(catch: public_catch) }
  # Three decimals of an exact coordinate are enough to call it a leak.
  let(:exact_coordinates) do
    %w[27.123 82.654 26.345 80.456 28.234 81.765]
  end
  let(:private_text) do
    %w[Privatehole PRIVATE-SPOT-NOTES Sharedhole SHARED-SPOT-NOTES PRIVATE-CATCH-NOTES PRIVATE-THREAD-COMMENT
       PRIVATE-SPOT-BITE]
  end

  before do
    create(:comment, commentable: private_spot, user: owner, body: 'PRIVATE-THREAD-COMMENT')
    create(:comment, commentable: honey_hole, user: owner, body: 'Great spot')
    viewer.follow(owner) # the owner's content reaches the viewer's crew feed
    # Bite reports (S2F-091): the viewer follows the owner, so the honey hole's
    # page shows this one in "Recent bite reports"; the private spot's never.
    create(:spot_report, user: owner, spot: honey_hole, note: 'CREW-BITE-NOTE', ice_thickness_in: 5)
    create(:spot_report, user: owner, spot: private_spot, note: 'PRIVATE-SPOT-BITE')
  end

  def leaks_in(body)
    (exact_coordinates + private_text).select { |secret| body.include?(secret) }
  end

  def expect_no_leak(key, path, **)
    get(path, **)

    leaks = leaks_in(response.body)
    expect(leaks).to be_empty, "#{key}: GET #{path} (#{response.status}) shows #{leaks}"
  end

  def sweep(key, block)
    instance_exec(&block).each do |path|
      expect_no_leak(key, path)
      expect_no_leak(key, path, as: :turbo_stream)
    end
  end

  describe 'for a signed-in angler with no access to the spots' do
    before { sign_in viewer }

    pages.each do |key, block|
      it("#{key} shows no exact coordinate and no private spot text") { sweep(key, block) }
    end
  end

  describe 'for a guest' do
    pages.each do |key, block|
      next unless RouteAccess.public?(key)

      it("#{key} shows no exact coordinate and no private spot text") { sweep(key, block) }
    end
  end

  describe 'the sweep itself' do
    it 'can see a coordinate: the verified public spot is exact for everyone' do
      get public_spot_path(verified_pier.slug)

      expect(response.body).to include('29.456789', '-83.567891')
    end

    it 'really renders the honey hole on the pages that list it, rounded' do
      sign_in viewer

      [spot_path(honey_hole), spots_path(tab: 'public'), public_spot_path(honey_hole.slug),
       public_spots_map_data_path, profile_path(owner, type: 'spots')].each do |path|
        get path

        expect(response.body).to include('Honeyhole'), "#{path} does not list the public spot"
      end
      get spot_path(honey_hole)
      expect(response.body).to include('28.23', '-81.77')
    end

    it 'really renders a shared catch, with the city of its listed spot at most' do
      get catch_share_path(CatchShare.token_for(honey_catch))
      expect(response.body).to include('Owner Olive', 'Tampa, Florida')
      expect(response.body).not_to include('Honeyhole', '28.23', '81.77')

      get catch_share_path(CatchShare.token_for(public_catch))
      expect(response.body).to include('Owner Olive', 'a secret spot')
    end

    it "really renders a crew bite report on the honey hole's page for a follower" do
      sign_in viewer

      get spot_path(honey_hole)
      expect(response.parsed_body.at_css('#crew_bite_reports').text).to include('CREW-BITE-NOTE')
    end

    it 'shows the owner the exact coordinates the sweep looks for' do
      sign_in owner

      get spot_path(private_spot)
      expect(leaks_in(response.body)).to include('27.123', '82.654', 'Privatehole')
    end

    it "shows no coordinate, place or spot text on the owner's own full season page" do
      create_list(:catch, 3, user: owner, fish: species, spot: private_spot, caught_at: private_catch.caught_at)
      sign_in owner

      get season_review_path(private_catch.caught_at.year)
      expect(response.parsed_body.at_css('#season_top_spot').text).to include('Privatehole')
      expect(leaks_in(response.body)).to eq(['Privatehole'])
      expect(response.body).not_to include('27.12', '82.65', 'Tampa')
    end

    it "shows no coordinate, place or spot text on the owner's own full baits page" do
      create_list(:catch, 3, user: owner, fish: species, spot: private_spot, bait_used: 'Green Senko',
                             caught_at: private_catch.caught_at, caught_at_zone: 'America/Chicago')
      create(:catch, user: owner, fish: species, spot: honey_hole, bait_used: 'green senko')
      sign_in owner

      get my_baits_path
      expect(response.parsed_body.at_css('#my_baits').text.squish)
        .to include('Green senko 4 catches · 2 spots', 'Best month', 'Biggest: Sweepfish')
      expect(leaks_in(response.body)).to eq([])
      expect(response.body).not_to match(/27\.12|82\.65|28\.23|81\.76|Honeyhole|Tampa|Florida|Chicago/)
    end

    it 'shows the angler a spot was shared with its exact coordinates' do
      sign_in friend

      get spot_path(shared_spot)
      expect(leaks_in(response.body)).to include('26.345', '80.456')
    end

    it 'covers every GET route of the app' do
      get_actions = RouteCoverage.entries.select { |entry| entry.verb == 'GET' }.map(&:key).uniq
                                 .reject { |key| RouteCoverage.framework?(key) }

      missing = get_actions - pages.keys
      expect(missing).to be_empty, "Add to `pages` in #{__FILE__}: #{missing.join(', ')}"
      expect(pages.keys - get_actions).to be_empty
    end
  end
end
