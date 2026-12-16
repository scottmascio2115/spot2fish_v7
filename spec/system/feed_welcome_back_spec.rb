# frozen_string_literal: true

require 'rails_helper'

# The welcome-back card (S2F-021) closes in place (S2F-024): its close button
# removes it with the reusable `dismissible` Stimulus controller, no request
# and no page load. Closing it by keyboard puts focus on the feed list (S2F-047),
# not back on <body>. Runs at desktop and mobile widths.
RSpec.describe 'Feed welcome-back card', :js, type: :system do
  include ActiveSupport::Testing::TimeHelpers

  # An angler whose last catch was 45 days ago: back after 30 quiet days. The
  # records are dated with the clock frozen; the browser and the app then run
  # on real time (a moved server clock would disagree with the browser), and
  # the 15-day margin over the threshold keeps the angler eligible.
  def returning_angler
    freeze_time do
      create(:user, created_at: 1.year.ago).tap do |user|
        create(:catch, :spotless, user: user, created_at: 45.days.ago, caught_at: 45.days.ago)
      end
    end
  end

  across_viewports do
    it 'an angler back from a break dismisses the card or taps log a catch' do
      sign_in_as(returning_angler)
      visit feed_path

      # Marks the current document: a page load would replace it and drop the mark.
      page.execute_script('window.welcomeBackSamePage = true')
      within('#welcome-back-card') do
        expect(page).to have_text('Welcome back!')
        close = find("button[aria-label='Dismiss welcome back']")
        page.execute_script('arguments[0].focus()', close)
        close.send_keys(:enter)
      end

      expect(page).to have_no_css('#welcome-back-card')
      expect(page).to have_no_text('Welcome back!')
      expect(page.evaluate_script('window.welcomeBackSamePage')).to be(true)
      expect(page).to have_current_path(feed_path)
      expect(page.evaluate_script('document.activeElement.id')).to eq('feed_items')

      Capybara.reset_sessions!
      sign_in_as(returning_angler)
      visit feed_path

      within('#welcome-back-card') { click_link 'Log a catch' }

      expect(page).to have_current_path(new_catch_path)
      expect(page).to have_css('h1', text: 'Log a Catch')
    end
  end
end
