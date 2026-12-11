# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Authentication', type: :system, js: true do
  across_viewports do
    describe 'signing up' do
      it 'creates an account and lands on the feed' do
        visit new_user_registration_path

        fill_in_md 'user_email', with: 'newangler@example.com'
        fill_in_md 'user_password', with: 'password'
        fill_in_md 'user_password_confirmation', with: 'password'
        fill_in_md 'user_birthdate', with: 20.years.ago.to_date.to_s
        check_md 'user[agreed_to_terms]', '1'
        click_md_button 'Sign up'

        # :confirmable is on — the account is created but unconfirmed, and the
        # user is held at the landing page until they verify their email.
        expect(page).to have_current_path(root_path)
        new_user = User.find_by(email: 'newangler@example.com')
        expect(new_user).to be_present
        expect(new_user).not_to be_confirmed
      end

      it 'rejects sign up without agreeing to the terms' do
        visit new_user_registration_path

        fill_in_md 'user_email', with: 'noterms@example.com'
        fill_in_md 'user_password', with: 'password'
        fill_in_md 'user_password_confirmation', with: 'password'
        fill_in_md 'user_birthdate', with: 20.years.ago.to_date.to_s
        click_md_button 'Sign up'

        expect(page).to have_content('must be accepted')
        expect(User.find_by(email: 'noterms@example.com')).to be_nil
      end

      it 'turns away an under-13 applicant without creating an account' do
        visit new_user_registration_path

        fill_in_md 'user_email', with: 'tooyoung@example.com'
        fill_in_md 'user_password', with: 'password'
        fill_in_md 'user_password_confirmation', with: 'password'
        fill_in_md 'user_birthdate', with: 10.years.ago.to_date.to_s
        check_md 'user[agreed_to_terms]', '1'
        click_md_button 'Sign up'

        expect(page).to have_current_path(root_path)
        expect(page).to have_css('#flash', text: 'not eligible to create an account', visible: :all)
        expect(User.find_by(email: 'tooyoung@example.com')).to be_nil
      end
    end

    describe 'confirming your email' do
      it 'blocks login until the emailed confirmation link is followed' do
        ActionMailer::Base.deliveries.clear

        visit new_user_registration_path
        fill_in_md 'user_email', with: 'rookie@example.com'
        fill_in_md 'user_password', with: 'password'
        fill_in_md 'user_password_confirmation', with: 'password'
        fill_in_md 'user_birthdate', with: 20.years.ago.to_date.to_s
        check_md 'user[agreed_to_terms]', '1'
        click_md_button 'Sign up'
        expect(page).to have_current_path(root_path)

        # The unconfirmed account can't sign in yet.
        sign_in_via_form('rookie@example.com')
        # Flashes fade out 1.5s after rendering, and these are full page loads
        # that block on external embeds — match the DOM, not visible text.
        expect(page).to have_css('#flash', text: 'confirm your email address before continuing', visible: :all)

        # Follow the confirmation link from the email (path only — Capybara runs
        # on its own port, so strip the host from the absolute URL in the body).
        link = ActionMailer::Base.deliveries.last.body.encoded[%r{/users/confirmation\?confirmation_token=[^"\s]+}]
        visit link
        expect(page).to have_css('#flash', text: 'successfully confirmed', visible: :all)

        # Now the angler can get in.
        sign_in_via_form('rookie@example.com')
        expect(page).to have_current_path(feed_path)
      end

      def sign_in_via_form(email, password: 'password')
        visit new_user_session_path
        fill_in_md 'user_email', with: email
        fill_in_md 'user_password', with: password
        click_md_button 'Log in'
      end
    end

    describe 'signing in' do
      let!(:user) { create(:user, email: 'angler@example.com', password: 'password') }

      it 'logs in with valid credentials' do
        visit new_user_session_path

        fill_in_md 'user_email', with: user.email
        fill_in_md 'user_password', with: 'password'
        click_md_button 'Log in'

        expect(page).to have_current_path(feed_path)
      end

      it 'rejects invalid credentials' do
        visit new_user_session_path

        fill_in_md 'user_email', with: user.email
        fill_in_md 'user_password', with: 'wrong-password'
        click_md_button 'Log in'

        # Failed logins bounce back to the landing page (login tab) with an
        # inline flash rather than the standalone sign-in page.
        expect(page).to have_current_path(root_path, ignore_query: true)
        expect(page).to have_css('#flash', text: 'Invalid', visible: :all)
      end
    end

    describe 'signing out' do
      let(:user) { create(:user) }

      it 'logs the user out' do
        sign_in_as(user)
        visit edit_user_registration_path

        click_button 'Sign Out'

        expect(page).to have_current_path(root_path)
        visit spots_path
        expect(page).to have_current_path(new_user_session_path)
      end
    end

    describe 'requesting a password reset' do
      let!(:user) { create(:user, email: 'forgot@example.com') }

      it 'sends reset instructions' do
        visit new_user_password_path

        fill_in_md 'user_email', with: user.email
        click_md_button 'Send me reset password instructions'

        # Paranoid mode: the same wording whether or not the email has an account.
        expect(page).to have_content('If your email address exists in our database')
        expect(ActionMailer::Base.deliveries.last.to).to eq([user.email])
      end

      it 'gives the same answer for an email with no account' do
        visit new_user_password_path

        fill_in_md 'user_email', with: 'nobody@example.com'
        click_md_button 'Send me reset password instructions'

        expect(page).to have_content('If your email address exists in our database')
        expect(page).to have_no_content('not found')
      end
    end

    describe 'editing the account' do
      let(:user) { create(:user, password: 'password') }

      it 'updates the email with the correct current password' do
        sign_in_as(user)
        visit edit_user_registration_path

        fill_in_md 'user_email', with: 'updated@example.com'
        fill_in_md 'user_current_password', with: 'password'
        click_md_button 'Update'

        # Devise redirects to the root path on a successful update.
        expect(page).to have_current_path(root_path)
        expect(user.reload.email).to eq('updated@example.com')
      end
    end
  end
end
