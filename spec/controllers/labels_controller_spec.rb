# frozen_string_literal: true

require 'rails_helper'

RSpec.describe LabelsController, type: :controller do
  let(:user) { FactoryBot.create(:user) }
  let(:spot) { FactoryBot.create(:spot) }
  let(:label) { FactoryBot.create(:label, user_id: user.id) }

  before do
    sign_in(user)
  end

  describe 'GET new' do
    it 'assigns labels' do
      get :new, params: { spot_id: spot.id }

      expect(assigns(:labels)).to eq(user.labels)
    end

    it 'renders the new template' do
      get :new, params: { spot_id: spot.id }

      expect(response).to render_template(:new)
    end
  end

  describe 'POST create' do
    it 'adds the label to the spot' do
      expect do
        post :create, params: { spot_id: spot.id, spot: { labels: label.id } }
      end.to change { spot.labels.count }.by(1)
    end

    it 'redirects to spots_path' do
      post :create, params: { spot_id: spot.id, spot: { labels: label.id } }

      expect(response).to redirect_to(spots_path)
    end

    it 'renders the new template if label is not added' do
      allow(controller).to receive(:add_label_to_spot).and_return(false)

      post :create, params: { spot_id: spot.id, spot: { labels: label.id } }

      expect(response).to render_template(:new)
    end
  end

  describe 'DELETE destroy' do
    it 'destroys the label' do
      label = FactoryBot.create(:label, user:)

      expect do
        delete :destroy, params: { id: label.id, spot_id: spot.id }
      end.to change { Label.count }.by(-1)
    end

    it 'redirects to spots_path' do
      delete :destroy, params: { id: label.id, spot_id: spot.id }

      expect(response).to redirect_to(spots_path)
    end
  end
end
