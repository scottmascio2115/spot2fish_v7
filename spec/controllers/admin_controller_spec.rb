# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AdminController, type: :controller do
  let(:user) { create(:user) }
  let(:admin) { create(:user, admin: true) }

  describe 'GET /admin' do
    it 'redirects non-admin users' do
      sign_in user
      get :index
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to match(/Admin: Access Denied/)
    end

    it 'allows admin users' do
      sign_in admin
      get :index
      expect(response).to be_successful
    end
  end
end
