# frozen_string_literal: true

require 'rails_helper'

# Admin::SentryTestsController#show (GET /admin/sentry_test, S2F-184) raises
# on purpose so an admin can confirm errors reach Sentry. The guest, member
# and old-address (/sentry_test, 301) examples live with the rest of the
# admin gate in spec/requests/admin_spec.rb; what Sentry receives is in
# spec/sentry/request_reporting_spec.rb. This file pins what only this
# endpoint has to get right: the exact message runbooks and alert rules match
# on, and that nothing but a signed-in, terms-agreed admin's GET reaches it.
RSpec.describe 'Admin::SentryTests', type: :request do
  describe 'GET /admin/sentry_test' do
    it 'raises the exact message alert rules match on, for an admin' do
      sign_in create(:user, :admin)

      # A String message matches exactly, not as a substring.
      expect { get '/admin/sentry_test' }.to raise_error(RuntimeError, 'This is a test error for Sentry.')
    end

    # Admin::BaseController runs ensure_eula! before authorize_admin!: an admin
    # who has not agreed to the terms is signed out, not handed an error page.
    it 'signs out an admin who has not agreed to the terms instead of raising' do
      # Acceptance is validated on create, so withdraw it afterwards.
      admin = create(:user, :admin)
      admin.update_column(:agreed_to_terms, false)
      sign_in admin

      expect { get '/admin/sentry_test' }.not_to raise_error
      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')

      get '/admin'
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'refuses a non-admin before the action runs, whatever format is asked for' do
      sign_in create(:user)

      expect { get '/admin/sentry_test', headers: { 'Accept' => 'application/json' } }.not_to raise_error
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq('Admin: Access Denied')
    end
  end

  # Only GET is routed: no other verb can make the app raise on demand.
  it 'has no route for any other verb, even for an admin' do
    sign_in create(:user, :admin)

    %i[post patch put delete].each do |verb|
      expect { process(verb, '/admin/sentry_test') }.not_to raise_error
      expect(response).to have_http_status(:not_found)
    end
  end
end
