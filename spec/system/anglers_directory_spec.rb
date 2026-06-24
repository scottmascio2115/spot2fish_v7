# frozen_string_literal: true

require 'rails_helper'

# The Anglers directory loads more anglers automatically as you scroll, and a
# debounced search box fuzzy-filters by display name without leaving the page.
# Runs at both desktop and mobile viewports via `across_viewports`.
RSpec.describe 'Anglers directory', type: :system, js: true do
  across_viewports do
    let(:me) { create(:user, email: 'me@example.com') }

    before { sign_in_as(me) }

    it 'pulls in the next page of anglers when the sentinel scrolls into view' do
      # Two pages' worth (30 per page) so a second page exists to pull in.
      create_list(:user, 35)

      visit profiles_path
      expect(page).to have_css('#anglers_items .m3-angler-card', count: 30)

      page.execute_script('window.scrollTo(0, document.body.scrollHeight)')

      expect(page).to have_css('#anglers_items .m3-angler-card', count: 35)
    end

    it 'fuzzy-filters anglers by display name as you type' do
      create(:user, display_name: 'Bass Master Bob')
      create(:user, display_name: 'Trout Tina')

      visit profiles_path
      expect(page).to have_content('Trout Tina')

      fill_in 'q', with: 'bass'

      expect(page).to have_content('Bass Master Bob')
      expect(page).to have_no_content('Trout Tina')
    end

    it 'opens the angler profile when you click their name from search results' do
      bob = create(:user, display_name: 'Bass Master Bob')

      visit profiles_path
      fill_in 'q', with: 'bass'
      expect(page).to have_content('Bass Master Bob')

      # The list lives in a turbo-frame; the name link must break out to a full
      # page navigation rather than resolve inside the frame ("Content missing").
      click_link 'Bass Master Bob'

      expect(page).to have_current_path(profile_path(bob))
      expect(page).to have_no_content('Content missing')
    end
  end
end
