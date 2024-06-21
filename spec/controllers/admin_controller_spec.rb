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

  describe 'GET /admin/top_users' do
    it 'redirects non-admin users' do
      sign_in user
      get :top_users
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to match(/Admin: Access Denied/)
    end

    it 'allows admin users' do
      sign_in admin
      get :top_users
      expect(response).to be_successful
    end
  end

  describe 'GET /admin/new_users' do
    it 'redirects non-admin users' do
      sign_in user
      get :new_users
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to match(/Admin: Access Denied/)
    end

    it 'allows admin users' do
      sign_in admin
      get :new_users
      expect(response).to be_successful
    end
  end

  describe 'GET /admin/last_logged_in' do
    it 'redirects non-admin users' do
      sign_in user
      get :last_logged_in
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to match(/Admin: Access Denied/)
    end

    it 'allows admin users' do
      sign_in admin
      get :last_logged_in
      expect(response).to be_successful
    end
  end
end
