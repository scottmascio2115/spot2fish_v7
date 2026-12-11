# frozen_string_literal: true

require 'rails_helper'

# The public unsubscribe form (/email_enroll -> POST /email) linked from every
# email footer. Each example is a way the form used to answer "You have
# successfully unsubscribed" while leaving the address enrolled.
RSpec.describe 'Email unsubscribe', type: :request do
  describe 'POST /email' do
    it 'unsubscribes a member' do
      user = create(:user, email: 'angler@example.com', email_enrolled: true)

      post email_path, params: { email: 'angler@example.com' }

      expect(user.reload.email_enrolled).to be(false)
      expect(response).to redirect_to(root_path)
    end

    it 'unsubscribes a member who types their address with capitals or stray spaces' do
      user = create(:user, email: 'angler@example.com', email_enrolled: true)

      post email_path, params: { email: ' Angler@Example.com ' }

      expect(user.reload.email_enrolled).to be(false)
      expect(EmailProspect.count).to eq(0)
    end

    it 'unsubscribes a member whose record no longer passes validation' do
      user = create(:user, email: 'legacy@example.com', email_enrolled: true)
      user.update_column(:agreed_to_terms, false) # legacy account that never accepted the terms

      post email_path, params: { email: 'legacy@example.com' }

      expect(user.reload.email_enrolled).to be(false)
    end

    it 'unsubscribes an enrolled email prospect' do
      prospect = EmailProspect.create!(email: 'lead@example.com')
      expect(prospect.email_enrolled).to be(true)

      post email_path, params: { email: 'lead@example.com' }

      expect(prospect.reload.email_enrolled).to be(false)
      expect(EmailProspect.enrolled.where(email: 'lead@example.com')).to be_empty
    end

    it 'unsubscribes an enrolled prospect regardless of letter case' do
      prospect = EmailProspect.create!(email: 'Lead@Example.com')

      post email_path, params: { email: 'lead@example.com' }

      expect(prospect.reload.email_enrolled).to be(false)
    end

    it 'records an unknown address as an opted-out prospect' do
      expect { post email_path, params: { email: 'stranger@example.com' } }
        .to change(EmailProspect, :count).by(1)

      expect(EmailProspect.last).to have_attributes(email: 'stranger@example.com', email_enrolled: false)
    end

    it 'does not claim success when no address was given' do
      post email_path, params: { email: '' }

      expect(response).to redirect_to(email_enroll_path)
      expect(flash[:alert]).to be_present
      expect(flash[:notice]).to be_blank

      follow_redirect!
      expect(response.body).to include('Please enter your email address.')
    end

    it 'does not crash on a nested email parameter' do
      post email_path, params: { email: { address: 'angler@example.com' } }

      expect(response).to redirect_to(email_enroll_path)
    end
  end
end
