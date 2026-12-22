# frozen_string_literal: true

require 'rails_helper'

# Each forecast frame can call NWS, so Rack::Attack caps it per angler and for
# the whole app (config/initializers/rack_attack.rb).
RSpec.describe 'Trip forecast rate limiting', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # Rack::Attack counts in its own cache, a :null_store in test; swap in a
  # memory store for these examples and restore it afterwards.
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
    Rack::Attack.cache.store = original
  end

  # Windows are epoch-aligned: freeze at the start of a 10-minute slot (which
  # also opens a 1-minute slot), so every request lands in one window.
  before do
    travel_to Time.zone.at((Time.current.to_i / 600) * 600)
    # No NWS here: the frame's work is not what is counted.
    allow(NwsForecast).to receive(:for).and_return(NwsForecast::Result.new(status: :outside_coverage, periods: []))
  end

  def trip_for(user)
    create(:trip, users: [user], creator: user, start_date: Time.current, end_date: 1.day.from_now).tap do |trip|
      trip.spots << create(:spot, users: [user])
    end
  end

  it 'lets an angler load 30 forecasts in 10 minutes, then 429s the 31st' do
    angler = create(:user)
    trip = trip_for(angler)
    sign_in angler

    30.times do
      get forecast_trip_path(trip)
      expect(response).to have_http_status(:ok)
    end
    travel 9.minutes

    get forecast_trip_path(trip)
    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/user')

    # The trip page itself is not counted.
    get trip_path(trip)
    expect(response).to have_http_status(:ok)
  end

  it 'counts a forecast path with a format suffix against the same limit' do
    angler = create(:user)
    trip = trip_for(angler)
    sign_in angler

    30.times { get "#{forecast_trip_path(trip)}.html" }
    get forecast_trip_path(trip)

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/user')
  end

  it 'counts a forecast path with a trailing slash against the same limit' do
    angler = create(:user)
    trip = trip_for(angler)
    sign_in angler

    30.times { get "#{forecast_trip_path(trip)}/" }
    get forecast_trip_path(trip)

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/user')
  end

  # Rails answers HEAD with the GET action, so a HEAD runs the frame (and NWS) too.
  it 'counts HEAD requests against the same per-angler limit' do
    angler = create(:user)
    trip = trip_for(angler)
    sign_in angler

    30.times do
      head forecast_trip_path(trip)
      expect(response).to have_http_status(:ok)
    end

    head forecast_trip_path(trip)
    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/user')
    get forecast_trip_path(trip)
    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/user')
    expect(NwsForecast).to have_received(:for).exactly(30).times
  end

  it 'counts HEAD requests against the global cap' do
    anglers = create_list(:user, 5)
    trips = anglers.map { |angler| trip_for(angler) }

    anglers.zip(trips).each do |angler, trip|
      sign_in angler
      24.times { head forecast_trip_path(trip) }
      sign_out angler
    end
    sixth = create(:user)
    sign_in sixth

    head forecast_trip_path(trip_for(sixth))
    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/global')
  end

  it 'two anglers on one IP each get their own 30' do
    first = create(:user)
    second = create(:user)
    first_trip = trip_for(first)
    second_trip = trip_for(second)

    sign_in first
    30.times { get forecast_trip_path(first_trip) }
    get forecast_trip_path(first_trip)
    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/user')

    sign_out first
    sign_in second
    get forecast_trip_path(second_trip)
    expect(response).to have_http_status(:ok)
  end

  it 'counts a signed-out visitor by IP' do
    trip = trip_for(create(:user))

    30.times { get forecast_trip_path(trip) }
    expect(response).to redirect_to(new_user_session_path)

    get forecast_trip_path(trip)
    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/user')
  end

  it 'the global cap 429s the 121st in a minute' do
    anglers = create_list(:user, 5)
    trips = anglers.map { |angler| trip_for(angler) }

    anglers.zip(trips).each do |angler, trip|
      sign_in angler
      24.times do
        get forecast_trip_path(trip)
        expect(response).to have_http_status(:ok)
      end
      sign_out angler
    end
    sixth = create(:user)
    sign_in sixth

    get forecast_trip_path(trip_for(sixth))
    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/global')
  end

  # The admin Trip forecast panel (S2F-082): rack-attack answers before the
  # controller, so a 429 never marks the angler as shown.
  it 'records nothing for a throttled request' do
    anglers = create_list(:user, 5)
    anglers.each do |angler|
      trip = trip_for(angler)
      sign_in angler
      24.times { get forecast_trip_path(trip) }
      sign_out angler
    end
    sixth = create(:user)
    sign_in sixth

    get forecast_trip_path(trip_for(sixth))

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('trip_forecast/global')
    expect(sixth.reload.trip_forecast_seen_at).to be_nil
    expect(anglers.first.reload.trip_forecast_seen_at).to be_present
  end
end
