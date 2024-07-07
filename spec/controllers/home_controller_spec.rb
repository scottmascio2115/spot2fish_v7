# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HomeController, type: :controller do
  describe '#index' do
    it 'responds with a 200 status code' do
      get :index
      expect(response).to have_http_status(:ok)
    end

    it 'renders the index template' do
      get :index
      expect(response).to render_template(:index)
    end

    it 'skips the authentication before action' do
      expect(controller).to receive(:authenticate_user!).never
      get :index
    end

    it 'skips the eula before action' do
      expect(controller).to receive(:ensure_eula!).never
      get :index
    end
  end
end
