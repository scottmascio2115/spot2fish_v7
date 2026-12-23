# frozen_string_literal: true

require 'rails_helper'

# The trip page's Forecast card (TripForecast) and its lazy frame,
# GET /trips/:id/forecast, against NWS faked at the HTTP level.
RSpec.describe 'Trip forecast', :nws_stub, type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:member) { create(:user) }
  # Rounds to NwsStub::POSITION (44.99,-93.12), whose points answer names the fixture forecast.
  let(:lake) { create(:spot, users: [member], name: 'Lake Harriet', lat: 44.987654, long: -93.123456) }
  let(:river) { create(:spot, users: [member], name: 'Mississippi Bend', lat: 45.1, long: -93.0) }
  let(:saturday) { 'Saturday: 72°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny' }
  let(:saturday_night) { 'Saturday Night: 55°F · W 5 mph · Mostly Clear' }
  let(:sunday) { 'Sunday: 78°F · S 15 to 20 mph, gusts to 30 mph · 60% rain · Chance Showers And Thunderstorms' }

  # The fixture's periods start on Saturday 2026-06-13 (-05:00); "today" is the Friday before.
  before { travel_to Time.utc(2026, 6, 12, 15, 0, 0) }

  def trip_with(spots, first_day: Date.new(2026, 6, 13), last_day: first_day, users: [member])
    create(:trip, name: 'Lake weekend', users: users, creator: users.first,
                  start_date: first_day.to_time(:utc) + 8.hours, end_date: last_day.to_time(:utc) + 17.hours)
      .tap { |trip| trip.spots << spots }
  end

  def stub_success(position = NwsStub::POSITION)
    stub_nws_points(position)
    stub_nws_forecast
  end

  def stub_flag(enabled)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:trip_forecast, anything).and_return(enabled)
  end

  def frame
    response.parsed_body.at_css('turbo-frame#trip_forecast')
  end

  describe 'the trip page' do
    before { sign_in member }

    it 'trip page renders a lazy forecast frame without calling NWS' do
      trip = trip_with([lake])

      get trip_path(trip)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Forecast', 'Loading forecast…')
      expect(frame['src']).to eq(forecast_trip_path(trip))
      expect(frame['loading']).to eq('lazy')
      expect(a_request(:any, /nws\.example\.test/)).not_to have_been_made
    end

    it 'shows when the forecast will appear for a trip more than 7 days out, without a frame' do
      trip = trip_with([lake], first_day: Date.new(2026, 6, 22), last_day: Date.new(2026, 6, 23))

      get trip_path(trip)

      expect(response.body).to include('Forecast', 'The forecast shows up here from Tue, Jun 16')
      later = response.parsed_body.at_css('.trip-forecast p.trip-forecast__note')
      expect(later.text.strip).to eq('The forecast shows up here from Tue, Jun 16.')
      expect(frame).to be_nil
      expect(a_request(:any, /nws\.example\.test/)).not_to have_been_made
    end

    it 'shows the card for a trip starting 6 days from now' do
      get trip_path(trip_with([lake], first_day: Date.new(2026, 6, 18)))

      expect(frame).to be_present
    end

    it 'shows no forecast card for an ended trip' do
      get trip_path(trip_with([lake], first_day: Date.new(2026, 6, 10), last_day: Date.new(2026, 6, 11)))

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Loading forecast', 'The forecast shows up here')
      expect(frame).to be_nil
    end

    it 'shows no forecast card for a trip without spots' do
      get trip_path(trip_with([]))

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Loading forecast', 'Forecast from the National Weather Service')
      expect(frame).to be_nil
    end
  end

  describe 'GET /trips/:id/forecast' do
    before { sign_in member }

    it 'renders the periods on the trip days for each spot' do
      stub_success
      stub_success('45.10,-93.00')
      trip = trip_with([river, lake])

      get forecast_trip_path(trip)

      expect(response).to have_http_status(:ok)
      expect(frame).to be_present
      blocks = frame.css('.trip-forecast__spot')
      expect(blocks.map { |block| block.at_css('.trip-forecast__spot-name').text.strip })
        .to eq(['Lake Harriet', 'Mississippi Bend'])
      blocks.each do |block|
        expect(block.css('li').map { |li| li.text.strip }).to eq([saturday, saturday_night])
      end
      expect(response.body).not_to include(sunday)
      expect(response.body).to include('Forecast from the National Weather Service')
      expect(response.body).not_to include('Later trip days', 'Forecast shown for the first 5 spots')
    end

    it 'renders both days of a two-day trip' do
      stub_success

      get forecast_trip_path(trip_with([lake], last_day: Date.new(2026, 6, 14)))

      expect(frame.css('li').map { |li| li.text.strip }).to include(saturday, saturday_night, sunday)
    end

    it 'says later trip days appear as the forecast reaches them' do
      stub_success

      get forecast_trip_path(trip_with([lake], last_day: Date.new(2026, 6, 20)))

      expect(response.body).to include('Later trip days appear as the forecast reaches them.')
    end

    it 'says the forecast covers the first 5 spots on a 6-spot trip' do
      stub_success
      spots = %w[Fox Bass Echo Alpha Delta Cedar].map do |name|
        create(:spot, users: [member], name: name, lat: 44.99, long: -93.12)
      end

      get forecast_trip_path(trip_with(spots))

      names = frame.css('.trip-forecast__spot-name').map { |name| name.text.strip }
      expect(names).to eq(%w[Alpha Bass Cedar Delta Echo])
      expect(frame.css('p.trip-forecast__note').map { |note| note.text.strip })
        .to eq(['Forecast shown for the first 5 spots.'])
    end

    it 'renders each spot as a title row and each period as a row with its name, without h6' do
      stub_success

      get forecast_trip_path(trip_with([lake]))

      expect(frame.css('h6, .card-text')).to be_empty
      spot = frame.at_css('details.trip-forecast__spot')
      expect(spot.at_css('summary.trip-forecast__summary > span.trip-forecast__spot-name').text).to eq('Lake Harriet')
      rows = spot.css('ul.trip-forecast__periods > li.trip-forecast__period')
      expect(rows.map { |row| row.at_css('.trip-forecast__when').text }).to eq(['Saturday:', 'Saturday Night:'])
      expect(rows.map { |row| row.at_css('.trip-forecast__details').text })
        .to eq(['72°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny', '55°F · W 5 mph · Mostly Clear'])
      expect(rows.map { |row| row.text.strip }).to eq([saturday, saturday_night])
    end

    it 'opens only the first spot with a forecast and closes the rest' do
      stub_success
      stub_success('45.10,-93.00')

      get forecast_trip_path(trip_with([river, lake]))

      spots = frame.css('details.trip-forecast__spot')
      names = spots.map { |spot| spot.at_css('.trip-forecast__spot-name').text }
      expect(names).to eq(['Lake Harriet', 'Mississippi Bend'])
      expect(spots.map { |spot| spot.key?('open') }).to eq([true, false])
      expect(spots.last.css('li.trip-forecast__period').size).to eq(2)
    end

    it 'opens the first spot with a forecast when the first spot has none' do
      stub_success
      stub_success('45.10,-93.00')
      # First by name, and outside NWS coverage.
      arctic = create(:spot, users: [member], name: 'Arctic Harbour', lat: -33.86, long: 151.21)
      stub_nws_points('-33.86,151.21', status: 404, body: '{}')

      get forecast_trip_path(trip_with([river, lake, arctic]))

      names = frame.css('.trip-forecast__spot-name').map(&:text)
      expect(names).to eq(['Arctic Harbour', 'Lake Harriet', 'Mississippi Bend'])
      spots = frame.css('details.trip-forecast__spot')
      expect(spots.map { |spot| [spot.at_css('.trip-forecast__spot-name').text, spot.key?('open')] })
        .to eq([['Lake Harriet', true], ['Mississippi Bend', false]])
    end

    it 'shows an unavailable spot as one line that does not open' do
      stub_success
      sydney = create(:spot, users: [member], name: 'Sydney Harbour', lat: -33.86, long: 151.21)
      stub_nws_points('-33.86,151.21', status: 404, body: '{}')

      get forecast_trip_path(trip_with([lake, sydney]))

      harbour = frame.at_css('div.trip-forecast__spot.trip-forecast__spot--unavailable')
      expect(harbour.at_css('.trip-forecast__spot-name').text).to eq('Sydney Harbour')
      expect(harbour.at_css('span.trip-forecast__note').text).to eq('Forecast unavailable')
      expect(harbour.css('details, summary, ul, li, p')).to be_empty
      expect(frame.css('details.trip-forecast__spot').size).to eq(1)
    end

    # allow_n_plus_one: the trip page's spot cards (spots/_spot) already query
    # per spot on main; S2F-155 only orders them (by name). The frame itself is checked
    # with prosopite on by every other example here.
    it "lists spots in the order of the trip's spot cards", :allow_n_plus_one do
      stub_success
      stub_success('45.10,-93.00')
      trip = trip_with([river, lake])

      get trip_path(trip)
      cards = response.parsed_body.css('turbo-frame#spots .m3-spot-card__title').map { |title| title.text.strip }
      get forecast_trip_path(trip)

      expect(cards).to eq(['Lake Harriet', 'Mississippi Bend'])
      expect(frame.css('.trip-forecast__spot-name').map(&:text)).to eq(cards)
    end

    it 'ends with the National Weather Service credit line' do
      stub_success

      get forecast_trip_path(trip_with([lake], last_day: Date.new(2026, 6, 20)))

      paragraphs = frame.css('p')
      expect(paragraphs.map { |paragraph| [paragraph['class'], paragraph.text.strip] }).to eq(
        [['trip-forecast__note', 'Later trip days appear as the forecast reaches them.'],
         ['trip-forecast__source', 'Forecast from the National Weather Service']]
      )
      expect(frame.element_children.last).to eq(paragraphs.last)
    end

    it 'shows Forecast unavailable for an uncovered spot and the forecast for the rest' do
      stub_success
      sydney = create(:spot, users: [member], name: 'Sydney Harbour', lat: -33.86, long: 151.21)
      stub_nws_points('-33.86,151.21', status: 404, body: '{}')

      get forecast_trip_path(trip_with([lake, sydney]))

      expect(response).to have_http_status(:ok)
      harbour = frame.css('.trip-forecast__spot').find { |block| block.text.include?('Sydney Harbour') }
      expect(harbour.text).to include('Forecast unavailable')
      expect(harbour.css('li')).to be_empty
      expect(frame.text).to include(saturday)
    end

    it 'shows Forecast unavailable when NWS errors' do
      stub_nws_points(status: 500, body: '{}')

      get forecast_trip_path(trip_with([lake]))

      expect(response).to have_http_status(:ok)
      expect(frame.text).to include('Lake Harriet', 'Forecast unavailable')
    end

    it 'sends only rounded positions to NWS' do
      stub_success('28.51,-81.41')
      spot = create(:spot, users: [member], name: 'Orlando Pond', lat: 28.512345, long: -81.412345)

      get forecast_trip_path(trip_with([spot]))

      expect(a_request(:get, nws_points_url('28.51,-81.41'))).to have_been_made.once
      expect(a_request(:get, /512345|412345/)).not_to have_been_made
      expect(response.body).not_to include('28.51', '81.41', '28.512345')
    end

    it 'shows spot names only: no coordinates, map or link' do
      stub_success

      get forecast_trip_path(trip_with([lake]))

      expect(frame.css('a, iframe, img, [data-controller]')).to be_empty
      expect(response.body).not_to include('44.98', '44.99', '93.12', 'weather.gov')
    end

    # The trip page only links the frame in the :soon window; asked for
    # directly outside it, the frame answers 404 and asks NWS for nothing.
    it 'returns 404 without calling NWS for a trip more than 7 days out' do
      stub_success
      trip = trip_with([lake], first_day: Date.new(2026, 6, 19))

      get forecast_trip_path(trip)

      expect(response).to have_http_status(:not_found)
      expect(a_request(:any, /nws\.example\.test/)).not_to have_been_made
    end

    it 'returns 404 without calling NWS for an ended trip' do
      stub_success
      trip = trip_with([lake], first_day: Date.new(2026, 6, 10), last_day: Date.new(2026, 6, 11))

      get forecast_trip_path(trip)

      expect(response).to have_http_status(:not_found)
      expect(a_request(:any, /nws\.example\.test/)).not_to have_been_made
    end

    it 'still renders the frame for a trip starting 6 days from now' do
      stub_success
      trip = trip_with([lake], first_day: Date.new(2026, 6, 18))

      get forecast_trip_path(trip)

      expect(response).to have_http_status(:ok)
      expect(frame).to be_present
    end

    it 'renders without the application layout' do
      stub_success

      get forecast_trip_path(trip_with([lake]))

      expect(response.body).not_to include('<html', '<nav')
    end

    it 'uses the same number of queries for 1 and 5 spots' do
      stub_success
      one = trip_with([lake])
      five = trip_with((1..5).map { |n| create(:spot, users: [member], name: "Spot #{n}", lat: 44.99, long: -93.12) })

      get forecast_trip_path(one) # warm-up
      small = count_queries(cached: true) { get forecast_trip_path(one) }
      large = count_queries(cached: true) { get forecast_trip_path(five) }

      expect(large).to eq(small)
      expect(frame.css('.trip-forecast__spot').size).to eq(5)
    end
  end

  describe 'who can see it' do
    it 'returns 404 for a trip the user is not a member of' do
      stranger = create(:user)
      sign_in stranger

      get forecast_trip_path(trip_with([lake]))

      expect(response).to have_http_status(:not_found)
      expect(a_request(:any, /nws\.example\.test/)).not_to have_been_made
    end

    it "keeps the trip page's not-found answer for a non-member (redirect to Spots)" do
      sign_in create(:user)

      get trip_path(trip_with([lake]))

      expect(response).to redirect_to(spots_path)
      expect(flash[:alert]).to eq('Record not found')
    end

    it 'lets a member who did not create the trip see it' do
      stub_success
      buddy = create(:user)
      trip = trip_with([lake], users: [member, buddy])
      sign_in buddy

      get forecast_trip_path(trip)

      expect(response).to have_http_status(:ok)
      expect(frame.text).to include(saturday)
    end

    it 'returns 404 to an angler who has left the trip' do
      buddy = create(:user)
      trip = trip_with([lake], users: [member, buddy])
      TripUser.where(trip: trip, user: buddy).delete_all
      sign_in buddy

      get forecast_trip_path(trip)

      expect(response).to have_http_status(:not_found)
      expect(a_request(:any, /nws\.example\.test/)).not_to have_been_made
    end

    it "does not show another member's private spot coordinates in the frame" do
      stub_success
      buddy = create(:user)
      honey_hole = create(:spot, users: [buddy], name: 'Honey Hole', lat: 44.987611, long: -93.123499,
                                 visibility: 'private_spot')
      trip = trip_with([honey_hole], users: [member, buddy])
      sign_in member

      get forecast_trip_path(trip)

      expect(frame.text).to include('Honey Hole', saturday)
      expect(response.body).not_to include('44.98', '93.12', '987611', '123499')
    end

    it 'redirects a signed-out visitor to sign in' do
      get forecast_trip_path(trip_with([lake]))

      expect(response).to redirect_to(new_user_session_path)
      expect(a_request(:any, /nws\.example\.test/)).not_to have_been_made
    end

    it 'sends a user without terms to the EULA page' do
      member.update_column(:agreed_to_terms, false)
      sign_in member

      get forecast_trip_path(trip_with([lake]))

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')
      expect(a_request(:any, /nws\.example\.test/)).not_to have_been_made
    end

    it 'hides the card and 404s the frame when trip_forecast is off' do
      stub_flag(false)
      sign_in member
      trip = trip_with([lake])

      get trip_path(trip)
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Loading forecast', 'partly_cloudy_day', forecast_trip_path(trip))
      expect(frame).to be_nil

      get forecast_trip_path(trip)
      expect(response).to have_http_status(:not_found)
      expect(a_request(:any, /nws\.example\.test/)).not_to have_been_made
    end

    it 'hides the later-trip sentence when trip_forecast is off' do
      stub_flag(false)
      sign_in member

      get trip_path(trip_with([lake], first_day: Date.new(2026, 6, 22)))

      expect(response.body).not_to include('The forecast shows up here')
    end
  end

  # The admin Trip forecast panel counts members the frame rendered for
  # (TripForecast.mark_shown!, S2F-082).
  describe 'recording who was shown the forecast' do
    def seen_at(user) = user.reload.trip_forecast_seen_at

    it 'records the member as shown when the forecast frame renders' do
      stub_success
      trip = trip_with([lake])
      sign_in member
      get trip_path(trip) # sign-in tracking writes the user on the first request
      member.update_column(:updated_at, 2.days.ago)

      expect { get forecast_trip_path(trip) }.not_to(change { member.reload.updated_at })

      expect(response).to have_http_status(:ok)
      expect(frame.text).to include('Lake Harriet', saturday)
      expect(seen_at(member)).to eq(Time.current)
    end

    it 'records a member shown only Forecast unavailable' do
      stub_nws_points(status: 500, body: '{}')
      sign_in member

      get forecast_trip_path(trip_with([lake]))

      expect(frame.text).to include('Forecast unavailable')
      expect(seen_at(member)).to eq(Time.current)
    end

    it 'does not write again within the hour' do
      stub_success
      trip = trip_with([lake])
      sign_in member
      get forecast_trip_path(trip)
      first = seen_at(member)

      travel 59.minutes
      get forecast_trip_path(trip)
      expect(response).to have_http_status(:ok)
      expect(seen_at(member)).to eq(first)

      travel 1.minute
      get forecast_trip_path(trip)
      expect(seen_at(member)).to eq(Time.current)
    end

    it 'records nothing for a non-member or with trip_forecast off' do
      stub_success
      trip = trip_with([lake])
      stranger = create(:user)
      sign_in stranger
      get forecast_trip_path(trip)
      expect(response).to have_http_status(:not_found)
      expect(seen_at(stranger)).to be_nil

      sign_out stranger
      stub_flag(false)
      sign_in member
      get forecast_trip_path(trip)
      expect(response).to have_http_status(:not_found)
      expect(seen_at(member)).to be_nil
    end

    it 'records nothing for a trip more than 7 days out' do
      sign_in member
      trip = trip_with([lake], first_day: Date.new(2026, 6, 22))

      get trip_path(trip)
      expect(response.body).to include('The forecast shows up here from')
      get forecast_trip_path(trip)

      expect(response).to have_http_status(:not_found)
      expect(seen_at(member)).to be_nil
    end

    it 'records nothing from the trip page itself or for an ended trip' do
      sign_in member

      get trip_path(trip_with([lake]))
      get forecast_trip_path(trip_with([lake], first_day: Date.new(2026, 6, 10), last_day: Date.new(2026, 6, 11)))

      expect(response).to have_http_status(:not_found)
      expect(seen_at(member)).to be_nil
    end

    # QA (S2F-082): the flag's real admins stage, the one the card says
    # trip_forecast stays at until this panel ships. Only the admin member sees
    # the frame, so only they are recorded.
    it 'records only the admin member at the admins stage of trip_forecast' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_TRIP_FORECAST' => 'admins'))
      stub_success
      admin = create(:user, :admin)
      trip = trip_with([lake], users: [member, admin])

      sign_in member
      get forecast_trip_path(trip)
      expect(response).to have_http_status(:not_found)
      sign_out member

      sign_in admin
      get forecast_trip_path(trip)
      expect(response).to have_http_status(:ok)

      expect(seen_at(member)).to be_nil
      expect(seen_at(admin)).to eq(Time.current)
    end

    it 'records nothing for a member who has not agreed to the terms' do
      stub_success
      member.update_column(:agreed_to_terms, false)
      trip = trip_with([lake])
      sign_in member

      get forecast_trip_path(trip)

      expect(response).to have_http_status(:redirect)
      expect(seen_at(member)).to be_nil
    end

    it 'records nothing for a signed-out request and leaves other members alone' do
      stub_success
      other = create(:user)
      trip = trip_with([lake], users: [member, other])

      get forecast_trip_path(trip)
      expect(response).to redirect_to(new_user_session_path)

      sign_in member
      get forecast_trip_path(trip)
      expect(response).to have_http_status(:ok)

      expect(seen_at(member)).to eq(Time.current)
      expect(seen_at(other)).to be_nil
    end
  end
end
