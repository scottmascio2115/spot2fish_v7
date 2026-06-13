# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Spots', type: :request do
  let(:user) { create(:user) }

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get spots_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  context 'when signed in' do
    before { sign_in user }

    describe 'GET /spots' do
      it 'lists the current user spots' do
        create(:spot, users: [user], name: 'Secret Lake')
        create(:spot, users: [create(:user)], name: 'Someone Elses Spot')

        get spots_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Secret Lake')
        expect(response.body).not_to include('Someone Elses Spot')
      end

      it 'filters via the sort dropdown' do
        get spots_path, params: { sort_by: '0' }
        expect(response).to have_http_status(:ok)
      end

      it 'paginates at 100 per page' do
        create_list(:spot, 101, users: [user])

        get spots_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('page=2')
      end
    end

    describe 'POST /spots' do
      let(:valid_params) do
        { spot: { name: 'New Spot', text: 'Great fishing', lat: '26.7', long: '-82.2', color: 'Blue' } }
      end

      it 'creates a spot and redirects to the index' do
        expect { post spots_path, params: valid_params }.to change(user.spots, :count).by(1)
        expect(response).to redirect_to(spots_path)
      end

      it 'attaches selected labels' do
        label = create(:label, user: user)
        post spots_path, params: valid_params.deep_merge(spot: { labels: [label.id.to_s] })

        expect(user.spots.last.labels).to include(label)
      end

      it 'rejects a spot without a name' do
        post spots_path, params: { spot: { name: '', lat: '26.7', long: '-82.2' } }
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    describe 'PATCH /spots/:id' do
      it 'updates the spot' do
        spot = create(:spot, users: [user], text: 'old')
        patch spot_path(spot), params: { spot: { text: 'updated notes' } }

        expect(response).to redirect_to(spots_path)
        expect(spot.reload.text).to eq('updated notes')
      end
    end

    describe 'DELETE /spots/:id' do
      it 'destroys the spot' do
        spot = create(:spot, users: [user])
        expect { delete spot_path(spot) }.to change(Spot, :count).by(-1)
      end
    end
  end
end
