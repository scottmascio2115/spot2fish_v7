# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Discover', type: :request do
  let(:user)     { create(:user) }
  let(:followed) { create(:user) }
  let(:stranger) { create(:user) }

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get discover_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  context 'when signed in' do
    before { sign_in user }

    describe 'Feed/Discover toggle' do
      it 'renders the toggle with Discover active' do
        get discover_path

        expect(response.body).to include('m3-segmented')
        active_link = response.body[/<a[^>]*m3-segmented__segment--active[^>]*>/]
        expect(active_link).to include(%(href="#{discover_path}"))
        expect(response.body).to include(%(href="#{feed_path}"))
      end
    end

    describe 'per-card follow button' do
      it 'shows a follow button on a card from an angler you do not follow' do
        spot = create(:spot, :public, users: [stranger], name: 'Stranger Reef')

        get discover_path

        frame_id = "follow_button_#{ActionView::RecordIdentifier.dom_id(spot)}_#{stranger.id}"
        expect(response.body).to include('m3-card-follow')
        expect(response.body).to include(frame_id)
      end

      it 'shows no follow button on your own card' do
        create(:spot, :public, users: [user], name: 'My Reef')

        get discover_path

        expect(response.body).not_to include('m3-card-follow')
      end

      it 'shows no follow button on a card from an angler you already follow' do
        user.follow(stranger)
        create(:spot, :public, users: [stranger], name: 'Friend Reef')

        get discover_path

        expect(response.body).not_to include('m3-card-follow')
      end
    end

    describe 'GET /discover (public feed)' do
      it 'shows public spots from anyone, even anglers you do not follow' do
        create(:spot, :public, users: [followed], name: 'Followed Public')
        create(:spot, users: [followed], name: 'Followed Private')
        create(:spot, :public, users: [stranger], name: 'Stranger Public')

        get discover_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Followed Public')
        expect(response.body).to include('Stranger Public')
        expect(response.body).not_to include('Followed Private')
      end

      it 'shows posts from official accounts without following them' do
        official = create(:user, :official, display_name: 'Spot2Fish Guides')
        create(:post, user: official, body: 'Official tip of the day')
        create(:post, user: stranger, body: 'Just some random angler')

        get discover_path

        expect(response.body).to include('Official tip of the day')
        expect(response.body).not_to include('Just some random angler')
      end

      it 'suggests fresh anglers you do not follow yet' do
        create(:user, display_name: 'Fresh Face')

        get discover_path

        expect(response.body).to include('Suggested anglers')
        expect(response.body).to include('Fresh Face')
      end

      it 'excludes anglers you already follow from the suggestions' do
        followed_already = create(:user, display_name: 'Old Friend')
        create(:user, display_name: 'New Angler')
        user.follow(followed_already)

        get discover_path

        expect(response.body).to include('New Angler')
        expect(response.body).not_to include('Old Friend')
      end

      it 'falls back to official accounts when you already follow everyone' do
        official = create(:user, :official, display_name: 'Tampa Bay Reports')
        user.follow(stranger) # the only non-official other angler
        user.follow(official)

        get discover_path

        expect(response.body).to include('Suggested anglers')
        expect(response.body).to include('Tampa Bay Reports')
      end

      it 'falls back to an empty state when there is no public content' do
        get discover_path

        expect(response.body).to include('Find Anglers to Follow')
      end

      it 'excludes shared/private spots from the public feed' do
        create(:spot, :shared, users: [followed], name: 'Shared Only')
        create(:spot, users: [followed], name: 'Private Only')

        get discover_path

        expect(response.body).not_to include('Shared Only')
        expect(response.body).not_to include('Private Only')
      end

      it 'hides reported public spots and reported official posts' do
        official = create(:user, :official, display_name: 'Spot2Fish Guides')
        create(:report, reportable: create(:post, user: official, body: 'Flagged official tip'), user: user)
        create(:post, user: official, body: 'Clean official tip')
        create(:report, reportable: create(:spot, :public, users: [stranger], name: 'Flagged Public'), user: user)
        create(:spot, :public, users: [stranger], name: 'Clean Public')

        get discover_path

        expect(response.body).to include('Clean official tip')
        expect(response.body).to include('Clean Public')
        expect(response.body).not_to include('Flagged official tip')
        expect(response.body).not_to include('Flagged Public')
      end

      it 'shows approximate (rounded) coordinates for a public spot in the feed' do
        create(:spot, :public, users: [followed], name: 'Reef', lat: 26.712345, long: -82.263210)

        get discover_path

        expect(response.body).to include('26.71')
        expect(response.body).not_to include('26.712345')
      end
    end

    describe 'GET /discover (nearby feed)' do
      it 'switches to nearby public spots when given coordinates' do
        create(:spot, :public, users: [stranger], name: 'Right Here', lat: 26.70, long: -82.26)
        create(:spot, :public, users: [stranger], name: 'Far Away', lat: 47.60, long: -122.33)

        get discover_path, params: { lat: 26.701, lng: -82.261 }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Right Here')
        expect(response.body).not_to include('Far Away')
      end

      it 'excludes the current user own spots from the nearby feed' do
        create(:spot, :public, users: [user], name: 'My Own Spot', lat: 26.70, long: -82.26)

        get discover_path, params: { lat: 26.701, lng: -82.261 }

        expect(response.body).not_to include('My Own Spot')
      end

      # The reference point is attacker-chosen: an exact "0.0 mi away" on a
      # spot whose card only shows rounded coordinates gives the real location away.
      it "labels distance to a spot's approximate area, never its exact position" do
        create(:spot, :public, users: [stranger], name: 'Honeyhole', lat: 26.704900, long: -82.264900)

        get discover_path, params: { lat: 26.704900, lng: -82.264900 }

        expect(response.body).to include('Honeyhole')
        expect(response.body).not_to include('0.0 mi away')
        expect(response.body).to include('0.5 mi away') # distance to the rounded 26.7, -82.26
      end

      it 'ignores malformed coordinates and renders the following feed' do
        get discover_path, params: { lat: 'oops', lng: '' }

        expect(response).to have_http_status(:ok)
      end

      it 'offers a "Find spots near me" control on the default feed' do
        get discover_path

        expect(response.body).to include('data-controller="geolocation bridge--geolocation"')
        expect(response.body).to include('Find spots near me')
      end

      it 'switches to the near-you view and offers a way back when given coordinates' do
        get discover_path, params: { lat: 26.701, lng: -82.261 }

        expect(response.body).to include('Public spots near you')
        expect(response.body).to include('Show everything')
        expect(response.body).not_to include('Find spots near me')
      end
    end

    describe 'infinite scroll' do
      it 'serves the next page as a turbo stream (append + next sentinel)' do
        official = create(:user, :official)
        Array.new(25) { |i| create(:post, user: official, body: format('DISCO-%02d', i)) }

        get discover_path(page: 1), as: :turbo_stream

        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(response.body).to include('action="append" target="discover_items"')
        expect(response.body).to include('action="replace" target="discover_pagination"')
        expect(response.body).to match(/data-infinite-scroll-url-value="[^"]*page=2/)
      end
    end
  end
end
