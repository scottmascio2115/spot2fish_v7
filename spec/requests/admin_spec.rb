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

    it 'gates the reports queue behind admin access' do
      sign_in create(:user)
      get admin_reports_path
      expect(response).to redirect_to(root_path)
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

    describe 'moderation' do
      it 'renders the reports queue' do
        create(:report, reportable: create(:post))
        get admin_reports_path
        expect(response).to have_http_status(:ok)
      end

      it 'allows content by dismissing its pending reports' do
        post = create(:post)
        report = create(:report, reportable: post)

        put_allow = lambda do
          post admin_reports_allow_path,
               params: { reportable_type: 'Post', reportable_id: post.id }
        end
        put_allow.call

        expect(report.reload).to be_dismissed
        expect(Post.not_under_review).to include(post)
        expect(response).to redirect_to(admin_reports_path)
      end

      it 'deletes reported content' do
        reported = create(:post)
        create(:report, reportable: reported)

        expect do
          post admin_reports_remove_path,
               params: { reportable_type: 'Post', reportable_id: reported.id }
        end.to change(Post, :count).by(-1)

        expect(response).to redirect_to(admin_reports_path)
      end

      it 'allows a reported spot by dismissing its pending reports' do
        spot = create(:spot)
        report = create(:report, reportable: spot)

        post admin_reports_allow_path,
             params: { reportable_type: 'Spot', reportable_id: spot.id }

        expect(report.reload).to be_dismissed
        expect(Spot.not_under_review).to include(spot)
      end

      it 'deletes a reported spot' do
        spot = create(:spot)
        create(:report, reportable: spot)

        expect do
          post admin_reports_remove_path,
               params: { reportable_type: 'Spot', reportable_id: spot.id }
        end.to change(Spot, :count).by(-1)
      end

      it 'rejects an unknown reportable type' do
        post admin_reports_allow_path,
             params: { reportable_type: 'User', reportable_id: create(:user).id }

        expect(response).to redirect_to(spots_path)
      end
    end
  end
end
