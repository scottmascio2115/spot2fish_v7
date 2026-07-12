# frozen_string_literal: true

require 'rails_helper'

# The public /fishing-spots/map page: a clustered Leaflet map of every
# publicly listed spot. Guests get name/location popups; signed-in users also
# see the approximate coords. Runs at desktop and mobile viewports.
RSpec.describe 'Public spots map', type: :system, js: true do
  across_viewports do
    # Central-US coords so the marker is inside the initial viewport even at
    # mobile width (zoom 4 over [39.8, -98.6] shows a narrow longitude band).
    let!(:public_spot) do
      create(:spot, :public, name: 'Rocky Point', city: 'Kansas City', state: 'Missouri',
                             lat: 39.0083, long: -94.4988)
    end

    before { create(:spot, name: 'Private Hole') } # must never reach the map

    it 'shows public spots as markers with a popup linking to the spot page' do
      visit public_spots_map_path

      # Only the public spot's marker renders (markers arrive via async fetch).
      expect(page).to have_css('path.leaflet-interactive', count: 1, wait: 10)

      find('path.leaflet-interactive').click

      within('.leaflet-popup') do
        expect(page).to have_content('Rocky Point')
        expect(page).to have_content('Kansas City, Missouri')
        expect(page).not_to have_content('approx.')
        expect(page).to have_link('View spot', href: public_spot_path(public_spot.slug))
      end
    end

    it 'renders a verified house spot as a marker (exact coords must stay numeric)' do
      public_spot.update!(verified: true)

      visit public_spots_map_path

      expect(page).to have_css('path.leaflet-interactive', count: 1, wait: 10)
    end

    it 'shows approximate coords in the popup for a signed-in user' do
      sign_in_as(create(:user))
      visit public_spots_map_path

      find('path.leaflet-interactive', wait: 10).click

      within('.leaflet-popup') do
        expect(page).to have_content("approx. #{public_spot.display_lat(nil)}, #{public_spot.display_long(nil)}")
      end
    end
  end
end
