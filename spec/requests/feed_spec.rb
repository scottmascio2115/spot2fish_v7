# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Feed', type: :request do
  let(:user)     { create(:user) }
  let(:followed) { create(:user) }
  let(:stranger) { create(:user) }

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get feed_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  context 'when signed in' do
    before { sign_in user }

    it 'shows posts from the user and the anglers they follow' do
      user.follow(followed)
      create(:post, user: user, body: 'My own update')
      create(:post, user: followed, body: 'Followed angler post')
      create(:post, user: stranger, body: 'Stranger post')

      get feed_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('My own update')
      expect(response.body).to include('Followed angler post')
      expect(response.body).not_to include('Stranger post')
    end

    it 'shows public spots from followed anglers and spots shared with the user' do
      user.follow(followed)
      create(:spot, :public, users: [followed], name: 'Followed Public Reef')
      shared = create(:spot, :shared, users: [stranger], name: 'Shared With Me Reef')
      create(:spot_share, spot: shared, user: user)
      create(:spot, users: [followed], name: 'Followed Private Reef')

      get feed_path

      expect(response.body).to include('Followed Public Reef')
      expect(response.body).to include('Shared With Me Reef')
      expect(response.body).not_to include('Followed Private Reef')
    end

    it 'renders an empty state that points to both composing and following' do
      get feed_path
      expect(response.body).to include('Your feed is quiet')
      expect(response.body).to include('Share your first post')
      expect(response.body).to include('Find Anglers')
    end
  end
end
