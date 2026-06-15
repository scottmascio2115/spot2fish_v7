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

    describe 'GET /discover (following feed)' do
      it 'shows public spots from followed anglers only' do
        user.follow(followed)
        create(:spot, :public, users: [followed], name: 'Followed Public')
        create(:spot, users: [followed], name: 'Followed Private')
        create(:spot, :public, users: [stranger], name: 'Stranger Public')

        get discover_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Followed Public')
        expect(response.body).not_to include('Followed Private')
        expect(response.body).not_to include('Stranger Public')
      end

      it 'falls back to an empty state with no follows' do
        get discover_path

        expect(response.body).to include('Find Anglers to Follow')
      end

      it 'excludes a followed angler non-public (shared/private) spots' do
        user.follow(followed)
        create(:spot, :shared, users: [followed], name: 'Shared Only')
        create(:spot, users: [followed], name: 'Private Only')

        get discover_path

        expect(response.body).not_to include('Shared Only')
        expect(response.body).not_to include('Private Only')
      end

      it 'shows approximate (rounded) coordinates for a public spot in the feed' do
        user.follow(followed)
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

      it 'ignores malformed coordinates and renders the following feed' do
        get discover_path, params: { lat: 'oops', lng: '' }

        expect(response).to have_http_status(:ok)
      end
    end
  end
end
