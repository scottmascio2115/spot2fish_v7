# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SpotsController, type: :controller do
  let(:user) { create(:user) }
  let(:spot) { create(:spot, user_ids: [user.id]) }

  describe 'GET #index' do
    before { sign_in user }

    let(:user)  { create(:user) }
    let(:label) { create(:label) }
    let(:spot) { create(:spot) }
    let(:spot_without_label) { create(:spot) }

    before do
      user.spots << spot
      spot.labels << label
      spot.labels.reload
    end

    context 'with valid sort_by parameter' do
      before do
        get :index, params: { sort_by: label.id }
      end

      it 'assigns @spots with filtered spots' do
        expect(assigns(:spots)).to eq([spot])
      end

      it 'does not assign @spots with spots that dont have label' do
        expect(assigns(:spots)).not_to include(spot_without_label)
      end

      it 'renders the turbo stream replace template' do
        expect(response).to have_http_status(:success)
        expect(response.body).to include('turbo-stream')
        expect(response.body).to include('spots')
        expect(response.body).to include(
          '<turbo-stream action="replace" target="spots"><template></template></turbo-stream>'
        )
      end
    end

    context 'with sort_by parameter as "0"' do
      before do
        get :index, params: { sort_by: '0' }
      end

      it 'assigns @spots with all spots' do
        expect(assigns(:spots)).to match_array(user.spots.includes(:labels).ordered)
      end

      it 'renders the turbo stream replace template' do
        expect(response).to have_http_status(:success)
        expect(response.body).to include('turbo-stream')
        expect(response.body).to include('spots')
        expect(response.body).to include(
          '<turbo-stream action="replace" target="spots"><template></template></turbo-stream>'
        )
      end
    end

    context 'without sort_by parameter' do
      before do
        get :index
      end

      it 'assigns @spots with all spots' do
        expect(assigns(:spots)).to match_array(user.spots.includes(:labels).ordered)
      end

      it 'renders the index template' do
        expect(response).to render_template(:index)
      end
    end
  end

  describe 'GET #show' do
    it 'returns a successful response' do
      sign_in user
      get :show, params: { id: spot.id }
      expect(response).to be_successful
    end

    it 'renders the show template' do
      sign_in user
      get :show, params: { id: spot.id }
      expect(response).to render_template(:show)
    end

    it 'assigns the requested spot to @spot' do
      sign_in user
      get :show, params: { id: spot.id }
      expect(assigns(:spot)).to eq(spot)
    end
  end

  describe 'GET #new' do
    it 'returns a successful response' do
      sign_in user
      get :new
      expect(response).to be_successful
    end

    it 'renders the new template' do
      sign_in user
      get :new
      expect(response).to render_template(:new)
    end

    it 'assigns a new spot to @spot' do
      sign_in user
      get :new
      expect(assigns(:spot)).to be_a_new(Spot)
    end
  end

  describe 'POST #create' do
    let(:spot_params) { attributes_for(:spot) }
    let(:label) { create(:label, user_id: user.id) }

    before do
      sign_in user
    end

    context 'with valid parameters' do
      it 'creates a new spot' do
        expect do
          post :create, params: { spot: spot_params }
        end.to change(Spot, :count).by(1)
      end

      it 'assigns the newly created spot to @spot' do
        post :create, params: { spot: spot_params }
        expect(assigns(:spot)).to be_a(Spot)
        expect(assigns(:spot)).to be_persisted
      end

      it 'redirects to the spots index page' do
        post :create, params: { spot: spot_params }
        expect(response).to redirect_to(spots_path)
      end

      it 'sets the flash notice message' do
        post :create, params: { spot: spot_params }
        expect(flash[:notice]).to eq('Spot was successfully created.')
      end

      context 'with labels present' do
        before do
          spot_params[:labels] = [0, label.id, '0'] # Assign label to spot
        end

        it 'adds the label to the spot' do
          expect(label.spots).to be_empty
          post :create, params: { spot: spot_params }
          expect(label.spots).to be_present
        end
      end
    end

    context 'with invalid parameters' do
      before do
        spot_params[:name] = '' # Invalid name
      end

      it 'does not create a new spot' do
        expect do
          post :create, params: { spot: spot_params }
        end.not_to change(Spot, :count)
      end

      it 'renders the new template' do
        post :create, params: { spot: spot_params }
        expect(response).to render_template(:new)
      end

      it 'sets the status code to unprocessable entity' do
        post :create, params: { spot: spot_params }
        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end

  describe 'GET #edit' do
    context 'when user is signed in' do
      before { sign_in user }

      it 'renders the edit template' do
        get :edit, params: { id: spot.id }
        expect(response).to render_template(:edit)
      end
    end

    context 'when user is not signed in' do
      it 'redirects to the sign-in page' do
        get :edit, params: { id: spot.id }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe 'PATCH #update' do
    let(:new_name) { 'New Spot Name' }
    let(:label) { create(:label, user_id: user.id) }

    context 'when user is signed in' do
      before { sign_in user }

      it 'updates the spot' do
        patch :update, params: { id: spot.id, spot: { name: new_name } }
        expect(spot.reload.name).to eq(new_name)
      end

      it 'redirects to the spots index page' do
        patch :update, params: { id: spot.id, spot: { name: new_name } }
        expect(response).to redirect_to(spots_path)
      end

      context 'when spot parameters are invalid' do
        let(:invalid_name) { '' }

        it 'renders the edit template' do
          patch :update, params: { id: spot.id, spot: { name: invalid_name } }
          expect(response).to render_template(:edit)
        end
      end

      context 'with labels present' do
        it 'adds the label to the spot' do
          expect(spot.labels).to be_empty
          patch :update, params: { id: spot.id, spot: { name: new_name, labels: [0, label.id, '0'] } }
          expect(spot.labels).to be_present
        end
      end

      context 'with labels not present' do
        it 'removes the label from the spot' do
          expect(spot.labels).to be_empty
          patch :update, params: { id: spot.id, spot: { name: new_name, labels: [0, label.id, '0'] } }
          expect(spot.labels).to be_present
          patch :update, params: { id: spot.id, spot: { name: new_name, labels: [0, '0'] } }
          expect(spot.labels.reload).to be_empty
        end
      end
    end

    context 'when user is not signed in' do
      it 'does not update the spot' do
        patch :update, params: { id: spot.id, spot: { name: new_name } }
        expect(spot.reload.name).not_to eq(new_name)
      end

      it 'redirects to the sign-in page' do
        patch :update, params: { id: spot.id, spot: { name: new_name } }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe 'DELETE #destroy' do
    context 'when user is signed in' do
      before { sign_in user }

      it 'destroys the spot' do
        delete :destroy, params: { id: spot.id }
        expect { spot.reload }.to raise_error ActiveRecord::RecordNotFound
      end

      it 'redirects to the spots index page' do
        delete :destroy, params: { id: spot.id }
        expect(response).to redirect_to(spots_path)
      end
    end

    context 'when user is not signed in' do
      it 'does not destroy the spot' do
        delete :destroy, params: { id: spot.id }
        expect { spot.reload }.not_to raise_error
      end

      it 'redirects to the sign-in page' do
        delete :destroy, params: { id: spot.id }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
