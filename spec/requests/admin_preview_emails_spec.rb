# frozen_string_literal: true

require 'rails_helper'

# POST /admin/invoke_welcome_email previews four different mailers, each with
# its own argument shape (three take a user id, one takes email:/name:
# keywords). The existing admin spec covers one branch and replaces the mailer
# with a double. These send every branch through the real mailer and template
# and assert on the outbox.
RSpec.describe 'Admin email previews', type: :request do
  let(:admin) { create(:user, :admin, email: 'admin@example.com', display_name: 'Captain Admin') }
  let(:deliveries) { ActionMailer::Base.deliveries }

  describe 'as an admin' do
    before do
      sign_in admin
      deliveries.clear
    end

    {
      welcome_email: 'Welcome to Spot2Fish!',
      ai_email: 'Spot2fish - 🎣 Introducing Skipper Your AI Fishing Guide by Spot2fish 🌊',
      announcement: "🎣 What's new on Spot2Fish — meet your crew",
      ios_announcement: '🎣 Spot2Fish is now on iPhone — get the app'
    }.each do |param, subject|
      it "delivers the #{param} preview to the signed-in admin only" do
        create(:user, email: 'bystander@example.com')

        post admin_invoke_welcome_email_path, params: { param => 'true' }

        expect(response).to redirect_to(admin_root_path)
        expect(deliveries.size).to eq(1)
        mail = deliveries.last
        expect(mail.to).to eq(['admin@example.com'])
        expect(mail.cc).to be_blank
        expect(mail.bcc).to be_blank
        expect(mail.subject).to eq(subject)
        expect(mail.from).to eq(['scott@spot2fish.com'])
      end
    end

    it 'greets the admin by name in the iOS announcement' do
      post admin_invoke_welcome_email_path, params: { ios_announcement: 'true' }

      html = deliveries.last.html_part || deliveries.last
      expect(html.body.decoded).to include('Captain Admin')
      expect(html.body.decoded).to include(AppStore::URL)
    end

    it 'sends nothing when no known preview is requested' do
      post admin_invoke_welcome_email_path, params: { something_else: 'true' }

      expect(response).to redirect_to(admin_root_path)
      expect(deliveries).to be_empty
    end

    it 'does not mark the admin as having received a broadcast' do
      post admin_invoke_welcome_email_path, params: { announcement: 'true' }
      post admin_invoke_welcome_email_path, params: { ios_announcement: 'true' }

      expect(admin.reload.attributes.slice('feature_announcement_sent_at', 'ios_announcement_sent_at').values)
        .to all(be_nil)
    end
  end

  describe 'without admin rights' do
    it 'sends nothing for a regular member' do
      sign_in create(:user)
      deliveries.clear

      post admin_invoke_welcome_email_path, params: { welcome_email: 'true' }

      expect(response).to redirect_to(root_path)
      expect(deliveries).to be_empty
    end

    it 'sends nothing for a guest' do
      deliveries.clear

      post admin_invoke_welcome_email_path, params: { ios_announcement: 'true' }

      expect(response).to redirect_to(new_user_session_path)
      expect(deliveries).to be_empty
    end
  end
end
