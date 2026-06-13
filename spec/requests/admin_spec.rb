# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin', type: :request do
  describe 'authorization' do
    it 'redirects a guest to sign in' do
      get admin_index_path
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'redirects a non-admin to the root with an alert' do
      sign_in create(:user)
      get admin_index_path

      expect(response).to redirect_to(root_path)
      follow_redirect!
      expect(response.body).to include('Admin: Access Denied')
    end
  end

  context 'as an admin' do
    let(:admin) { create(:user, :admin) }

    before { sign_in admin }

    describe 'dashboards' do
      it 'renders every admin page' do
        [admin_index_path, admin_top_users_path, admin_new_users_path,
         admin_last_logged_in_path, admin_messages_path, admin_email_prospects_path].each do |path|
          get path
          expect(response).to have_http_status(:ok), "expected #{path} to be OK"
        end
      end
    end

    describe 'POST /admin/email_prospect' do
      it 'creates a valid prospect' do
        expect do
          post admin_email_prospect_path, params: { email_prospect: { email: 'lead@example.com' } }
        end.to change(EmailProspect, :count).by(1)

        expect(response).to redirect_to(admin_index_path)
      end

      it 'rejects an invalid prospect' do
        expect do
          post admin_email_prospect_path, params: { email_prospect: { email: '' } }
        end.not_to change(EmailProspect, :count)

        expect(response).to redirect_to(admin_index_path)
      end
    end

    describe 'POST /admin/invoke_welcome_email' do
      it 'triggers the welcome mailer' do
        create(:user, email: 'scottmascio@gmail.com')
        mailer = double(deliver_now: true)
        allow(WelcomeEmailer).to receive(:send_welcome_email).and_return(mailer)

        post admin_invoke_welcome_email_path, params: { welcome_email: 'true' }

        expect(WelcomeEmailer).to have_received(:send_welcome_email)
        expect(response).to redirect_to(root_path)
      end
    end
  end
end
