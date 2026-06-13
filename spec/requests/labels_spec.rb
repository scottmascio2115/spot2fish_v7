# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Labels', type: :request do
  let(:user) { create(:user) }

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get users_labels_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  context 'when signed in' do
    before { sign_in user }

    describe 'user labels' do
      it 'renders the labels index' do
        create(:label, user: user, name: 'Bass Hole')
        get users_labels_path

        expect(response).to have_http_status(:ok)
      end

      it 'creates a label and redirects to spots' do
        expect do
          post users_labels_path, params: { label: { name: 'Reef', description: 'rocky' } }
        end.to change(user.labels, :count).by(1)

        expect(response).to redirect_to(spots_path)
      end

      it 'destroys a label' do
        label = create(:label, user: user)
        expect { delete users_label_path(label) }.to change(Label, :count).by(-1)
      end
    end

    describe 'spot-scoped labels' do
      let(:spot) { create(:spot, users: [user]) }
      let!(:label) { create(:label, user: user) }

      it 'attaches a label to a spot' do
        post spot_labels_path(spot), params: { spot: { labels: label.id } }

        expect(response).to redirect_to(spots_path)
        expect(spot.reload.labels).to include(label)
      end

      it 'removes a label' do
        spot.labels << label
        expect { delete spot_label_path(spot, label) }.to change(Label, :count).by(-1)
      end
    end
  end
end
