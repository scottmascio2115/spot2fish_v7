# frozen_string_literal: true

require 'rails_helper'

# DevSessionsController is a passwordless login (CSRF-exempt, can mint an admin
# session). Its route is only drawn in development, so no request spec can
# reach it and it had no coverage. These pin both locks: the route is absent
# outside development, and the action itself refuses even if a route to it
# were ever mounted.
RSpec.describe DevSessionsController, type: :controller do
  describe 'routing' do
    it 'is not mounted outside development', type: :routing do
      expect(post: '/dev/login').not_to be_routable
      expect(Rails.application.routes.named_routes.key?(:dev_login)).to be(false)
    end
  end

  describe 'POST #create' do
    before do
      @routes = ActionDispatch::Routing::RouteSet.new.tap do |set|
        set.draw { post 'dev/login', to: 'dev_sessions#create' }
      end
      request.env['devise.mapping'] = Devise.mappings[:user]
    end

    context 'when the app is not running in development' do
      it 'is forbidden and signs nobody in' do
        create(:user)

        post :create

        expect(response).to have_http_status(:forbidden)
        expect(controller.current_user).to be_nil
      end

      it 'never hands out an admin session' do
        create(:user, :admin)

        post :create, params: { admin: '1' }

        expect(response).to have_http_status(:forbidden)
        expect(controller.current_user).to be_nil
      end

      it 'creates no account' do
        expect { post :create, params: { admin: '1' } }.not_to change(User, :count)
      end
    end

    context 'when the app is running in development' do
      before { allow(Rails.env).to receive(:development?).and_return(true) }

      it 'signs in an existing regular user and remembers them' do
        admin = create(:user, :admin)
        user = create(:user)

        post :create

        expect(response).to have_http_status(:redirect)
        expect(controller.current_user).to eq(user)
        expect(controller.current_user).not_to eq(admin)
        expect(user.reload.remember_created_at).to be_present
      end

      it 'signs in a dev account even while failed sign-ins have it locked' do
        user = create(:user)
        user.lock_access!

        post :create

        expect(response).to have_http_status(:redirect)
        expect(controller.current_user).to eq(user)
      end

      it 'signs in an existing admin only when asked for one' do
        admin = create(:user, :admin)
        create(:user)

        post :create, params: { admin: '1' }

        expect(controller.current_user).to eq(admin)
      end

      it 'creates a confirmed, terms-agreed dev account when none exists' do
        expect { post :create }.to change(User, :count).by(1)

        created = User.last
        expect(created).to have_attributes(email: 'user@spot2fish.com', admin: false, agreed_to_terms: true)
        expect(created).to be_confirmed
        expect(controller.current_user).to eq(created)
      end

      it 'accepts terms for a user who has not agreed, so the EULA gate does not bounce them' do
        user = create(:user)
        user.update_column(:agreed_to_terms, false)

        post :create

        expect(user.reload.agreed_to_terms).to be(true)
      end
    end
  end
end
