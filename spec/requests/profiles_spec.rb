# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Profiles', type: :request do
  let(:user)  { create(:user, email: 'me@example.com') }
  let(:other) { create(:user, email: 'angler@example.com') }

  before { sign_in user }

  describe 'GET /profiles' do
    it 'lists other anglers but not the current user' do
      other
      get profiles_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Angler')
      expect(response.body).not_to include('me@example.com')
    end
  end

  describe 'GET /profiles/:id' do
    it 'shows only the angler public spots' do
      create(:spot, :public, users: [other], name: 'Open Water')
      create(:spot, users: [other], name: 'Secret Hole')

      get profile_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Open Water')
      expect(response.body).not_to include('Secret Hole')
    end

    it 'hides reported posts and spots from the profile timeline' do
      create(:report, reportable: create(:post, user: other, body: 'Flagged update'), user: user)
      create(:post, user: other, body: 'Clean update')
      create(:report, reportable: create(:spot, :public, users: [other], name: 'Flagged Spot'), user: user)
      create(:spot, :public, users: [other], name: 'Clean Spot')

      get profile_path(other)

      expect(response.body).to include('Clean update')
      expect(response.body).to include('Clean Spot')
      expect(response.body).not_to include('Flagged update')
      expect(response.body).not_to include('Flagged Spot')
    end

    it 'shows a Follow button on another angler profile' do
      get profile_path(other)
      expect(response.body).to include("follow_#{other.id}")
    end

    it 'reflects an existing follow as Following' do
      user.follow(other)
      get profile_path(other)
      expect(response.body).to include("unfollow_#{other.id}")
    end

    it 'hides the follow button on your own profile' do
      get profile_path(user)
      expect(response.body).not_to include("follow_#{user.id}")
      expect(response.body).not_to include("unfollow_#{user.id}")
    end
  end

  describe 'GET /profiles/:id/followers' do
    it 'lists the anglers following the user' do
      fan = create(:user, email: 'fan@example.com')
      fan.follow(other)

      get followers_profile_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Followers')
      expect(response.body).to include(profile_path(fan))
    end

    it 'shows an empty message when there are no followers' do
      get followers_profile_path(other)
      expect(response.body).to include('No followers yet.')
    end
  end

  describe 'GET /profiles/:id/following' do
    it 'lists the anglers the user follows' do
      other.follow(user)

      get following_profile_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Following')
      expect(response.body).to include(profile_path(user))
    end

    it 'shows an empty message when not following anyone' do
      get following_profile_path(other)
      expect(response.body).to include('Not following anyone yet.')
    end
  end
end
