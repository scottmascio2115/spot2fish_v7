# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Landing page', :js, type: :system do
  across_viewports do
    let(:login_tab) { find("button[data-panel='login'][data-auth-toggle-target='tab']") }

    it 'shows the hero with the sign-up panel by default and toggles to log in' do
      visit root_path

      expect(page).to have_content('Your A.I. fishing guide.')
      expect(page).to have_css("[data-auth-toggle-target='panel'][data-panel='signup']:not([hidden])")
      expect(page).to have_css("[data-auth-toggle-target='panel'][data-panel='login'][hidden]", visible: :all)

      login_tab.click

      expect(page).to have_css("[data-auth-toggle-target='panel'][data-panel='login']:not([hidden])")
      expect(page).to have_css("[data-auth-toggle-target='panel'][data-panel='signup'][hidden]", visible: :all)
    end

    it 'calls out the angler community features' do
      visit root_path

      expect(page).to have_content('a fishing crew')
      expect(page).to have_content('Follow your crew')
      expect(page).to have_content('Discover spots')
    end

    it 'shows the App Store badge in the hero' do
      visit root_path

      expect(page).to have_link('Download on the App Store', href: AppStore::URL)
    end

    # The browser blocking the frame fails the example (spec/support/csp_violations.rb).
    it 'shows the demo video without the browser blocking it' do
      visit root_path

      video = find('.m3-video-card iframe[title="Spot2Fish demo video"]')
      expect(video[:src]).to start_with('https://www.youtube-nocookie.com/embed/')
    end

    describe 'public spots map teaser' do
      # Central-US coords so the marker is inside the initial viewport even at
      # mobile width (zoom 4 over [39.8, -98.6] shows a narrow longitude band).
      let!(:public_spot) do
        create(:spot, :public, name: 'Rocky Point', city: 'Kansas City', state: 'Missouri',
                               lat: 39.0083, long: -94.4988)
      end

      before { create(:spot, name: 'Private Hole') } # must never reach the landing map

      it 'lazy-loads only public spots once scrolled into view and links to the full map' do
        visit root_path

        expect(page).to have_content('Real spots, on a real map')
        scroll_to find('.m3-us-map--teaser')

        # Markers arrive via async fetch after the IntersectionObserver fires.
        expect(page).to have_css('path.leaflet-interactive', count: 1, wait: 10)
        expect(page).to have_link('See the full map', href: public_spots_map_path)
      end
    end

    it 'lets a visitor sign up inline and prompts them to confirm their email' do
      visit root_path

      fill_in_md 'signup_user_email', with: 'inline-signup@example.com'
      fill_in_md 'signup_user_password', with: 'password'
      fill_in_md 'signup_user_password_confirmation', with: 'password'
      fill_in_md 'signup_user_birthdate', with: 20.years.ago.to_date.to_s
      check_md 'user[agreed_to_terms]', '1'
      click_md_button 'Sign up'

      # Confirmation is required (allow_unconfirmed_access_for = 0): the new,
      # unconfirmed account is created but not signed in, so we stay on the
      # landing page with a "check your email" prompt rather than the feed.
      #
      # Match the flash in the DOM (visible: :all), not as visible text: it
      # auto-dismisses (removals_controller.js). The countdown now waits for
      # `load`, so the old race — this form is a full page load
      # (data-turbo="false") that waits on external embeds — is gone, but the
      # DOM match stays as the timing-independent assertion.
      expect(page).to have_current_path(root_path)
      expect(page).to have_css('#flash', text: 'confirmation link', visible: :all)
      new_user = User.find_by(email: 'inline-signup@example.com')
      expect(new_user).to be_present
      expect(new_user).not_to be_confirmed
    end

    it 'shows sign-up validation errors inline on the landing page' do
      visit root_path

      fill_in_md 'signup_user_email', with: 'mismatch@example.com'
      fill_in_md 'signup_user_password', with: 'password'
      fill_in_md 'signup_user_password_confirmation', with: 'different'
      fill_in_md 'signup_user_birthdate', with: 20.years.ago.to_date.to_s
      check_md 'user[agreed_to_terms]', '1'
      click_md_button 'Sign up'

      expect(page).to have_content("doesn't match Password")
      expect(User.find_by(email: 'mismatch@example.com')).to be_nil
    end

    describe 'with an existing angler' do
      let!(:user) { create(:user, email: 'angler@example.com', password: 'password') }

      it 'logs in inline and lands on the feed' do
        visit root_path
        login_tab.click

        fill_in_md 'login_user_email', with: user.email
        fill_in_md 'login_user_password', with: 'password'
        click_md_button 'Log in'

        expect(page).to have_current_path(feed_path)
      end

      it 'shows an inline flash for bad login credentials' do
        visit root_path
        login_tab.click

        fill_in_md 'login_user_email', with: user.email
        fill_in_md 'login_user_password', with: 'wrong-password'
        click_md_button 'Log in'

        expect(page).to have_current_path(root_path, ignore_query: true)
        expect(page).to have_css('#flash', text: 'Invalid', visible: :all)
        expect(page).to have_css("[data-auth-toggle-target='panel'][data-panel='login']:not([hidden])")
      end
    end
  end
end
