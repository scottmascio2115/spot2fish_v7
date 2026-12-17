# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Trips', :js, type: :system do
  across_viewports do
    let(:user) { create(:user) }

    before { sign_in_as(user) }

    describe 'creating a trip' do
      it 'creates a trip with dates and a spot, with no participants field' do
        spot = create(:spot, users: [user], name: 'Trip Spot')

        visit new_trip_path

        expect(page).to have_no_css('#trip_emails')
        expect(page).to have_no_content('Participants')
        expect(page).to have_no_content(/receive an invite/i)

        fill_in_md 'trip_name', with: 'Keys Weekend'
        fill_in_md 'trip_start_date', with: '2026-07-01 08:00'
        fill_in_md 'trip_end_date', with: '2026-07-02 17:00'
        select_md 'trip_spots_attributes_0_id', value: spot.id
        click_md_button 'Save'

        expect(page).to have_content('Trip was successfully created')

        trip = user.trips.reload.last
        expect(trip.name).to eq('Keys Weekend')
        expect(trip.spots).to include(spot)
        expect(ActiveRecord::Base.connection.select_value('SELECT COUNT(*) FROM trip_emails')).to eq(0)

        visit trips_path
        expect(page).to have_content('Keys Weekend')
        expect(page).to have_content('Trip Spot')
      end
    end

    describe 'nested spot rows' do
      it 'adds another spot row via the nested-form controller' do
        create(:spot, users: [user])

        visit new_trip_path

        expect(page).to have_css('.nested-form-wrapper', count: 1)
        click_button 'Add Spot'
        expect(page).to have_css('.nested-form-wrapper', count: 2)
      end
    end

    describe 'viewing a trip' do
      it 'names the trip in the breadcrumb and lists its dates and spots' do
        spot = create(:spot, users: [user], name: 'Reef Stop')
        trip = create(:trip, users: [user], name: 'Summer Run', spots: [spot])

        visit trip_path(trip)

        within 'nav[aria-label="breadcrumb"]' do
          expect(page).to have_link('Back to Trips', href: trips_path)
          expect(page).to have_content('Summer Run')
          expect(page).to have_no_content('Current Page')
        end
        expect(page).to have_content('Reef Stop')
      end
    end

    describe 'deleting a trip' do
      it 'removes the trip and confirms it is gone' do
        trip = create(:trip, users: [user], name: 'Throwaway Trip')

        visit trip_path(trip)
        click_link "Delete #{trip.name.titleize} Trip"

        expect(page).to have_content('Trip was successfully destroyed')
        expect(page).to have_no_css("##{ActionView::RecordIdentifier.dom_id(trip)}")
        expect(Trip.exists?(trip.id)).to be(false)
      end
    end
  end
end
