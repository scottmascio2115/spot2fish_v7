# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Users::LabelsController, type: :controller do
  let(:user) { FactoryBot.create(:user) }
  let!(:label) { FactoryBot.create(:label, user:) }

  before do
    sign_in(user)
  end

  describe 'GET index' do
    it 'assigns labels' do
      get :index

      expect(assigns(:labels)).to eq(user.labels)
    end

    it 'renders the index template' do
      get :index

      expect(response).to render_template(:index)
    end
  end

  describe 'GET show' do
    it 'assigns the label' do
      get :show, params: { id: label.id }

      expect(assigns(:label)).to eq(label)
    end

    it 'renders the show template' do
      get :show, params: { id: label.id }

      expect(response).to render_template(:show)
    end
  end

  describe 'GET new' do
    it 'assigns a new label' do
      get :new

      expect(assigns(:label)).to be_a_new(Label)
    end

    it 'renders the new template' do
      get :new

      expect(response).to render_template(:new)
    end
  end

  describe 'POST create' do
    let(:valid_params) { { label: FactoryBot.attributes_for(:label) } }
    let(:invalid_params) { { label: { name: nil } } }

    context 'with valid params' do
      it 'creates a new label' do
        expect do
          post :create, params: valid_params
        end.to change { Label.count }.by(1)
      end

      it 'redirects to spots_path' do
        post :create, params: valid_params

        expect(response).to redirect_to(spots_path)
      end
    end

    context 'with invalid params' do
      it 'does not create a new label' do
        expect do
          post(:create, params: invalid_params)
        end.to_not(change { Label.count })
      end

      it 'renders the new template' do
        post :create, params: invalid_params

        expect(response).to render_template(:new)
      end
    end
  end

  describe 'DELETE destroy' do
    it 'destroys the label' do
      expect(user.labels.reload).to be_present
      delete :destroy, params: { id: label.id }
      expect(user.labels.reload).to be_empty
    end

    it 'redirects to spots_path' do
      delete :destroy, params: { id: label.id }

      expect(response).to redirect_to(spots_path)
    end
  end
end
