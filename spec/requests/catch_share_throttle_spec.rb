# frozen_string_literal: true

require 'rails_helper'

# /c/ is open to anyone, so one address may ask for 120 shared catches a minute
# (config/initializers/rack_attack.rb).
RSpec.describe 'Shared catch rate limiting', type: :request do
  include_context 'at the start of a throttle window'

  # Rack::Attack counts in its own cache, a :null_store in test.
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rack::Attack.cache.store = original
  end

  it 'throttles the 121st request in a minute' do
    120.times { |n| get "/c/guess#{n}" }
    expect(response).to have_http_status(:not_found)

    get '/c/another'
    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('catch_shares/ip')

    # Another address, another page and the next minute are not affected.
    get '/c/another', env: { 'REMOTE_ADDR' => '203.0.113.9' }
    expect(response).to have_http_status(:not_found)
    get faq_path
    expect(response).to have_http_status(:ok)
    travel 1.minute
    get '/c/another'
    expect(response).to have_http_status(:not_found)
  end

  it 'counts suffix, slash and HEAD variants' do
    30.times do
      get '/c/guess.html'
      get '/c/guess/'
      head '/c/guess'
      get 'http://www.example.com//c/guess' # Rails squeezes the slashes and routes it
    end
    expect(response).to have_http_status(:not_found)

    ['/c/guess', '/c/guess.html', '/c/guess/', 'http://www.example.com//c/guess'].each do |path|
      get path
      expect(response).to have_http_status(:too_many_requests), path
    end
    head '/c/guess'
    expect(response).to have_http_status(:too_many_requests)
  end

  it 'counts photo requests' do
    record = create(:catch, :public, spot: nil)
    attach_screened_photo(record)
    page = catch_share_path(CatchShare.token_for(record))

    60.times do
      get page
      get "#{page}/photo"
      expect(response).to have_http_status(:ok)
    end

    ["#{page}/photo", "#{page}/photo.jpg", "#{page}/photo/", page].each do |path|
      get path
      expect(response).to have_http_status(:too_many_requests), path
    end
  end

  it 'does not count the logbook, whose path starts with the same letter' do
    121.times { get '/catches' }

    expect(response).to redirect_to(new_user_session_path)
  end
end
