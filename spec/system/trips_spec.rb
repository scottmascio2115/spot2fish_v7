# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Trips', type: :system, js: true do
  let(:user) { create(:user) }

  before { sign_in_as(user) }

  describe 'creating a trip' do
    it 'creates a trip with dates, a spot, and a participant' do
      spot = create(:spot, users: [user], name: 'Trip Spot')

      visit new_trip_path

      fill_in_md 'trip_name', with: 'Keys Weekend'
      fill_in_md 'trip_start_date', with: '2026-07-01 08:00'
      fill_in_md 'trip_end_date', with: '2026-07-02 17:00'
      select_md 'trip_spots_attributes_0_id', value: spot.id
      fill_in_md 'trip_emails', with: 'buddy@example.com'
      click_md_button 'Save'

      expect(page).to have_content('Trip was successfully created')

      trip = user.trips.reload.last
      expect(trip.name).to eq('Keys Weekend')
      expect(trip.spots).to include(spot)
      expect(trip.trip_emails.pluck(:email)).to include('buddy@example.com')
    end
  end

  describe 'nested spot rows' do
    it 'adds another spot row via the nested-form controller' do
      create(:spot, users: [user])

      visit new_trip_path

      expect(page).to have_selector('.nested-form-wrapper', count: 1)
      click_button 'Add Spot'
      expect(page).to have_selector('.nested-form-wrapper', count: 2)
    end
  end
end
