# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Geocode search rate limiting', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # Rack::Attack tallies requests in Rails.cache, which is a :null_store in test
  # so nothing is ever counted. Swap in a real memory store for these examples
  # and restore it afterward so the throttle doesn't leak into other specs.
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
    Rack::Attack.cache.store = original
  end

  # Rack::Attack windows are epoch-aligned, so a burst that happens to straddle
  # a boundary splits its tally across two windows and never trips the limit.
  # Freeze the clock at the start of a 5-minute slot (which also opens a
  # 1-minute geocode/global slot) so every request lands in the same window.
  before do
    travel_to Time.zone.at((Time.current.to_i / 300) * 300)
    sign_in user
  end

  let(:user) { create(:user) }

  it 'lets a burst of 30 location searches from one IP through, then 429s the 31st' do
    30.times do |i|
      get feed_path(type: 'public_spots', q: "town-#{i}")
      expect(response).not_to have_http_status(:too_many_requests)
    end

    get feed_path(type: 'public_spots', q: 'one-town-too-many')

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('geocode/ip')
  end

  # /feed.html reaches the same action, so it must share the plain path's counter.
  it 'counts searches made with a format suffix against the same limit' do
    30.times do |i|
      get "#{feed_path}.html", params: { type: 'public_spots', q: "town-#{i}" }
      expect(response).not_to have_http_status(:too_many_requests)
    end

    get "#{feed_path}.html", params: { type: 'public_spots', q: 'one-town-too-many' }

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('geocode/ip')
  end

  it 'does not count public-spot browsing without a query' do
    31.times do
      get feed_path(type: 'public_spots')
      expect(response).not_to have_http_status(:too_many_requests)
    end
  end

  context 'across many addresses' do
    include_context 'at the start of a throttle window'

    def searcher_address(index) = "10.9.0.#{index + 1}"

    # One search per address, so geocode/ip (30 per address) never trips:
    # only the app-wide minute cap can refuse the 61st.
    it '429s the 61st location search in a minute across many addresses' do
      60.times do |i|
        get feed_path(type: 'public_spots', q: "town-#{i}"), env: { 'REMOTE_ADDR' => searcher_address(i) }
        expect(response).to have_http_status(:ok)
        expect(request.env['rack.attack.matched']).to be_nil
      end

      get feed_path(type: 'public_spots', q: 'one-town-too-many'), env: { 'REMOTE_ADDR' => searcher_address(60) }

      expect(response).to have_http_status(:too_many_requests)
      expect(request.env['rack.attack.matched']).to eq('geocode/global')
    end
  end
end
