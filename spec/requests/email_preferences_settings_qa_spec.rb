# frozen_string_literal: true

require 'rails_helper'

# QA for S2F-011 (the Emails switch on /me/edit): unhappy paths beyond the
# card's named examples.
RSpec.describe 'Email preference settings (unhappy paths)', type: :request do
  let(:user) { create(:user, email_enrolled: true) }

  # trophy_beaten_notice (S2F-035) also renders the Emails section; it stays
  # unset here, as in production until Scott turns it on.
  def with_winback_flag(value)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('FEATURE_WINBACK_EMAIL', anything).and_return(value)
    allow(ENV).to receive(:fetch).with('FEATURE_TROPHY_BEATEN_NOTICE', anything).and_return('')
  end

  describe 'signed out' do
    it 'sends GET /me/edit and PATCH /me to sign in without touching preferences' do
      get edit_my_profile_path
      expect(response).to redirect_to(new_user_session_path)

      patch my_profile_path, params: { user: { email_preferences: { 'winback' => '0' } } }
      expect(response).to redirect_to(new_user_session_path)
      expect(user.reload.email_opt_outs).to eq([])
    end

    it 'follows the unsubscribe page settings link to sign in, then lands on the Emails switch' do
      post unsubscribe_path(token: user.generate_token_for(:unsubscribe), type: 'winback'),
           params: { 'List-Unsubscribe' => 'One-Click' }
      href = response.parsed_body.at_css('#unsubscribe a', text: 'Manage email settings')['href']
      expect(href).to eq('/me/edit')
      expect(href).not_to include('token')

      get href
      expect(response).to redirect_to(new_user_session_path)

      expect(user.reload.email_opt_outs).to eq(%w[winback])
      sign_in user
      get href
      box = response.parsed_body.at_css('md-checkbox[name="user[email_preferences][winback]"]')
      expect(box).to be_present
      expect(box['checked']).to be_nil
    end
  end

  describe 'forged submits' do
    before { sign_in user }

    it 'ignores a scalar or array in place of the preferences hash' do
      user.opt_out_of_email!(:winback)

      patch my_profile_path, params: { user: { display_name: 'Scalar', email_preferences: 'winback' } }
      expect(response).to redirect_to(profile_path(user))
      expect(user.reload.email_opt_outs).to eq(%w[winback])

      patch my_profile_path, params: { user: { display_name: 'Array', email_preferences: %w[1] } }
      expect(response).to redirect_to(profile_path(user))
      expect(user.reload.email_opt_outs).to eq(%w[winback])
      expect(user.display_name).to eq('Array')
    end

    it 'does not let the form write the columns directly' do
      patch my_profile_path,
            params: { user: { email_opt_outs: %w[newsletter admin], email_enrolled: false, admin: true } }

      expect(response).to redirect_to(profile_path(user))
      user.reload
      expect(user.email_opt_outs).to eq([])
      expect(user.email_enrolled).to be(true)
      expect(user.admin).to be(false)
    end
  end

  describe 'flag off, old form' do
    before do
      sign_in user
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:winback_email, anything).and_return(false)
    end

    it 'keeps an existing opt-out whether or not the old form sends the switch' do
      user.opt_out_of_email!(:winback)

      patch my_profile_path, params: { user: { display_name: 'Old form' } }
      expect(user.reload.email_opt_outs).to eq(%w[winback])

      patch my_profile_path, params: { user: { display_name: 'Stale tab', email_preferences: { 'winback' => '1' } } }
      expect(response).to redirect_to(profile_path(user))
      expect(user.reload.email_opt_outs).to eq(%w[winback])
      expect(user.display_name).to eq('Stale tab')
    end
  end

  describe 'FEATURE_WINBACK_EMAIL=admins (the shipping rollout)' do
    it 'shows the switch to an admin and hides it from a member' do
      with_winback_flag('admins')

      sign_in user
      get edit_my_profile_path
      expect(response.body).not_to include('user[email_preferences]')

      admin = create(:user, admin: true)
      sign_in admin
      get edit_my_profile_path
      expect(response.body).to include('Reminders about my saved spots and catches')
    end

    it 'hides the switch from everyone when the flag is unset in production terms' do
      with_winback_flag('')
      admin = create(:user, admin: true)
      sign_in admin

      get edit_my_profile_path

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('user[email_preferences]')
    end
  end
end
