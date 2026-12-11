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
  before { travel_to Time.zone.at((Time.current.to_i / 300) * 300) }
  after { travel_back }

  let(:user) { create(:user) }

  before { sign_in user }

  it 'lets a burst of 30 location searches from one IP through, then 429s the 31st' do
    30.times do |i|
      get feed_path(type: 'public_spots', q: "town-#{i}")
      expect(response).not_to have_http_status(:too_many_requests)
    end

    get feed_path(type: 'public_spots', q: 'one-town-too-many')

    expect(response).to have_http_status(:too_many_requests)
  end

  # /feed.html reaches the same action, so it must share the plain path's counter.
  it 'counts searches made with a format suffix against the same limit' do
    30.times do |i|
      get "#{feed_path}.html", params: { type: 'public_spots', q: "town-#{i}" }
      expect(response).not_to have_http_status(:too_many_requests)
    end

    get "#{feed_path}.html", params: { type: 'public_spots', q: 'one-town-too-many' }

    expect(response).to have_http_status(:too_many_requests)
  end

  it 'does not count public-spot browsing without a query' do
    31.times do
      get feed_path(type: 'public_spots')
      expect(response).not_to have_http_status(:too_many_requests)
    end
  end
end
