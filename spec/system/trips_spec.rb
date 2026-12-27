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
      # A trip under way lazy-loads its Forecast frame (S2F-081); NWS is faked
      # one level up, at NwsForecast, so no example here reaches the network.
      let(:forecast_days) { [Time.current, 1.day.from_now] }

      before do
        periods = forecast_days.map do |starts|
          NwsForecast::Period.new(name: starts.strftime('%A'), starts_at: starts, ends_at: starts + 12.hours,
                                  temperature_f: 64, wind_speed: '5 to 10 mph', wind_direction: 'SW', gust_mph: 20,
                                  precip_pct: nil, short_forecast: 'Sunny')
        end
        allow(NwsForecast).to receive(:for).and_return(NwsForecast::Result.new(status: :ok, periods: periods))
      end

      it 'fills the Forecast card in from its lazy frame for a trip under way' do
        spot = create(:spot, users: [user], name: 'Reef Stop')
        trip = create(:trip, users: [user], creator: user, name: 'Summer Run', spots: [spot],
                             start_date: Time.current, end_date: 1.day.from_now)

        visit trip_path(trip)

        within '.trip-forecast' do
          expect(page).to have_content('Forecast')
          # The end day's period, which is a trip day whenever the page loads.
          line = "#{forecast_days.last.strftime('%A')}: 64°F · SW 5 to 10 mph, gusts to 20 mph · Sunny"
          expect(page).to have_content(line)
          expect(page).to have_content('Forecast from the National Weather Service')
          expect(page).to have_no_content('Loading forecast')
        end
      end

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
        message = accept_confirm { click_link "Delete #{trip.name.titleize} Trip" }

        expect(message).to eq("Delete this trip? This can't be undone.")
        expect(page).to have_content('Trip was successfully destroyed')
        expect(page).to have_no_css("##{ActionView::RecordIdentifier.dom_id(trip)}")
        expect(Trip.exists?(trip.id)).to be(false)
      end

      # S2F-210 (delete_confirm): dismissing the confirm deletes nothing.
      it 'keeps the trip when the confirm is dismissed' do
        trip = create(:trip, users: [user], name: 'Throwaway Trip')

        visit trip_path(trip)
        dismiss_confirm { click_link "Delete #{trip.name.titleize} Trip" }

        expect(page).to have_link("Delete #{trip.name.titleize} Trip")
        expect(page).to have_current_path(trip_path(trip))
        expect(Trip.exists?(trip.id)).to be(true)
      end
    end
  end
end
