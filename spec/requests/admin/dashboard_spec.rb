# frozen_string_literal: true

require 'rails_helper'

# Admin::DashboardController#send_welcome_email (POST /admin/invoke_welcome_email)
# after S2F-013: the previews are a table, the win-back recap is behind the
# winback_email flag and goes out with deliver_later, the others still go out
# inline. Subjects, bodies and the dashboard button are covered in
# spec/requests/admin_preview_emails_spec.rb; this file pins the delivery mode,
# the recipient and the audience state for each branch of the action.
RSpec.describe 'Admin::Dashboard', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 9, 12) }
  let(:admin) { create(:user, :admin, email: 'skipper-admin@example.com') }
  let(:deliveries) { ActionMailer::Base.deliveries }

  around { |example| travel_to(now) { example.run } }

  before { deliveries.clear }

  describe 'POST /admin/invoke_welcome_email' do
    context 'with the win-back preview as an admin' do
      before { sign_in admin }

      it 'enqueues one recap for the admin, delivers it later, and leaves winback_email_sent_at as it was' do
        earlier = now - 45.days
        admin.update!(winback_email_sent_at: earlier)
        member = create(:user, email: 'member@example.com')

        expect { post admin_invoke_welcome_email_path, params: { winback: '1' } }
          .to have_enqueued_mail(WinbackMailer, :recap).with(admin.id).exactly(:once)
        expect(response).to redirect_to(admin_root_path)
        expect(flash[:notice]).to eq('Email sent to your account.')
        expect(deliveries).to be_empty

        perform_enqueued_jobs

        expect(deliveries.map(&:to)).to eq([['skipper-admin@example.com']])
        expect(admin.reload.winback_email_sent_at).to eq(earlier)
        expect(member.reload.winback_email_sent_at).to be_nil
      end

      it 'sends nothing while the winback_email flag is off' do
        stub_const('ENV', ENV.to_h.merge('FEATURE_WINBACK_EMAIL' => 'off'))

        expect { post admin_invoke_welcome_email_path, params: { winback: '1' } }
          .not_to have_enqueued_mail(WinbackMailer, :recap)
        perform_enqueued_jobs

        expect(response).to redirect_to(admin_root_path)
        expect(deliveries).to be_empty
        expect(admin.reload.winback_email_sent_at).to be_nil
      end
    end

    it 'redirects a non-admin away and sends them no win-back recap' do
      member = create(:user)
      sign_in member

      expect { post admin_invoke_welcome_email_path, params: { winback: '1' } }
        .not_to have_enqueued_mail(WinbackMailer, :recap)
      perform_enqueued_jobs

      expect(response).to redirect_to(root_path)
      expect(deliveries).to be_empty
      expect(member.reload.winback_email_sent_at).to be_nil
    end

    context 'with the existing previews as an admin' do
      before { sign_in admin }

      %i[welcome_email ai_email announcement ios_announcement].each do |param|
        it "still delivers the #{param} preview to the admin inside the request" do
          post admin_invoke_welcome_email_path, params: { param => '1' }

          expect(response).to redirect_to(admin_root_path)
          expect(deliveries.map(&:to)).to eq([['skipper-admin@example.com']])
          expect(enqueued_jobs).to be_empty
        end
      end
    end
  end
end
