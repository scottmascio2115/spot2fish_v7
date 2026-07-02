# frozen_string_literal: true

require 'rails_helper'

# End-to-end coverage for the feed's split spot tabs: "My Spots" (own + shared
# with me) and "Public Spots" (browse everything, or search near a typed /
# shared location). Runs at desktop and mobile viewports.
RSpec.describe 'Feed spot tabs', type: :system, js: true do
  across_viewports do
    let(:me)     { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com', display_name: 'Mike') }

    before do
      Geocoder::Lookup::Test.add_stub('tampa', [{ 'coordinates' => [27.95, -82.46] }])
      sign_in_as(me)
    end

    it 'shows own and shared spots under My Spots, without strangers' do
      create(:spot, users: [me], name: 'Ownspot Reef')
      create(:spot_share, user: me, spot: create(:spot, users: [angler], name: 'Sharedcove Ledge'))
      create(:spot, :public, users: [angler], name: 'Strangerhole Flats')

      visit feed_path(type: 'my_spots')

      expect(page).to have_content('Ownspot Reef')
      expect(page).to have_content('Sharedcove Ledge')
      expect(page).not_to have_content('Strangerhole Flats')
    end

    it 'browses all public spots and narrows to a searched location' do
      create(:spot, :public, users: [angler], name: 'Tampareef Flats', lat: 27.96, long: -82.45)
      create(:spot, :public, users: [angler], name: 'Orlandolake Point', lat: 28.54, long: -81.38)

      visit feed_path(type: 'public_spots')

      # Browse mode: everything public, newest first
      expect(page).to have_content('Browsing the newest public spots')
      expect(page).to have_content('Tampareef Flats')
      expect(page).to have_content('Orlandolake Point')

      fill_in 'q', with: 'tampa'
      click_button 'Search'

      # Located mode: in-radius only, with a distance label
      expect(page).to have_content('nearest first')
      expect(page).to have_content('Tampareef Flats')
      expect(page).to have_content('mi away')
      expect(page).not_to have_content('Orlandolake Point')
    end

    it 'offers a use-my-location button and recovers from an unknown location' do
      create(:spot, :public, users: [angler], name: 'Tampareef Flats', lat: 27.96, long: -82.45)
      Geocoder::Lookup::Test.add_stub('atlantis', [])

      visit feed_path(type: 'public_spots')
      expect(page).to have_button('Use my location')

      fill_in 'q', with: 'atlantis'
      click_button 'Search'

      expect(page).to have_content("couldn't find that location")
      expect(page).to have_content('Tampareef Flats') # browse fallback keeps the tab useful
    end
  end
end
