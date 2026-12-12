# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Spot sharing & visibility', type: :request do
  let(:owner)  { create(:user) }
  let(:friend) { create(:user) }

  describe 'GET /spots/:id authorization' do
    it 'forbids viewing another user private spot' do
      sign_in friend
      spot = create(:spot, users: [owner])

      get spot_path(spot)

      expect(response).to redirect_to(spots_path)
    end

    it 'allows viewing a public spot owned by someone else' do
      sign_in friend
      spot = create(:spot, :public, users: [owner], name: 'Open Water')

      get spot_path(spot)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Open Water')
    end

    it 'allows a granted user to view a shared spot' do
      sign_in friend
      spot = create(:spot, :shared, users: [owner], name: 'Inside Tip')
      create(:spot_share, spot: spot, user: friend)

      get spot_path(spot)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Inside Tip')
    end

    it 'forbids a non-granted user from viewing a shared spot' do
      sign_in friend
      spot = create(:spot, :shared, users: [owner])

      get spot_path(spot)

      expect(response).to redirect_to(spots_path)
    end

    it 'hides the Edit button from a non-owner viewing a public spot' do
      sign_in friend
      spot = create(:spot, :public, users: [owner])

      get spot_path(spot)

      expect(response.body).not_to include("edit_spot_#{spot.id}")
    end
  end

  describe 'PATCH /spots/:id sharing' do
    before { sign_in owner }

    it 'only shares with users the owner follows' do
      owner.follow(friend)
      stranger = create(:user)
      spot = create(:spot, users: [owner])

      patch spot_path(spot), params: {
        spot: { visibility: 'shared', shared_user_ids: [friend.id, stranger.id] }
      }

      expect(spot.reload.shared_users).to include(friend)
      expect(spot.shared_users).not_to include(stranger)
    end

    it 'clears shares when visibility is not shared' do
      owner.follow(friend)
      spot = create(:spot, :shared, users: [owner])
      create(:spot_share, spot: spot, user: friend)

      patch spot_path(spot), params: {
        spot: { visibility: 'public_spot', shared_user_ids: [friend.id] }
      }

      expect(spot.reload.shared_users).to be_empty
      expect(spot).to be_public_spot
    end

    # The quick-rename field on the show page sends the name and nothing else.
    it 'keeps the shares when the form does not send a visibility' do
      owner.follow(friend)
      spot = create(:spot, :shared, users: [owner])
      create(:spot_share, spot: spot, user: friend)

      patch spot_path(spot), params: { spot: { name: 'North Jetty' } }

      expect(spot.reload.name).to eq('North Jetty')
      expect(spot.shared_users).to contain_exactly(friend)
      expect(spot).to be_shared
    end

    it 'never takes an id list without a visibility' do
      owner.follow(friend)
      spot = create(:spot, :shared, users: [owner])

      patch spot_path(spot), params: { spot: { shared_user_ids: [friend.id] } }

      expect(spot.reload.shared_users).to be_empty
    end

    it 'persists a public visibility change' do
      spot = create(:spot, users: [owner])

      patch spot_path(spot), params: { spot: { visibility: 'public_spot' } }

      expect(spot.reload).to be_public_spot
    end

    it 'ignores shared_user_ids when the visibility is not shared' do
      owner.follow(friend)
      spot = create(:spot, users: [owner])

      patch spot_path(spot), params: {
        spot: { visibility: 'private_spot', shared_user_ids: [friend.id] }
      }

      expect(spot.reload.shared_users).to be_empty
      expect(spot).to be_private_spot
    end
  end

  describe 'POST /spots create with visibility' do
    before { sign_in owner }

    it 'creates a public spot' do
      post spots_path, params: {
        spot: { name: 'New Public', lat: 26.7, long: -82.2, visibility: 'public_spot' }
      }

      expect(owner.spots.reload.last).to be_public_spot
    end
  end

  describe 'index isolation regression' do
    it 'never lists other anglers public spots under /spots' do
      sign_in owner
      create(:spot, :public, users: [friend], name: 'Someone Elses Public')

      get spots_path

      expect(response.body).not_to include('Someone Elses Public')
    end
  end
end
