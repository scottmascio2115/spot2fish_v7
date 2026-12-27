# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Signup rate limiting', type: :request do
  include_context 'at the start of a throttle window'

  # Rack::Attack tallies requests in Rails.cache, which is a :null_store in test
  # so nothing is ever counted. Swap in a real memory store for these examples
  # and restore it afterward so the throttle doesn't leak into other specs.
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
    Rack::Attack.cache.store = original
  end

  def signup_params
    {
      user: {
        email: "rate-#{SecureRandom.hex(4)}@example.com",
        password: 'password',
        password_confirmation: 'password',
        agreed_to_terms: '1',
        birthdate: 20.years.ago.to_date.to_s
      }
    }
  end

  it 'lets a burst of 5 signups from one IP through, then 429s the 6th' do
    5.times do
      post user_registration_path, params: signup_params
      expect(response).not_to have_http_status(:too_many_requests)
    end

    post user_registration_path, params: signup_params

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('registrations/ip')
    expect(response.body).to include('Skipper needs a breather')
  end

  # Rails routes a format suffix or trailing slash to the same action, so they
  # must share the plain path's counter rather than start a fresh one.
  %w[.html .json /].each do |suffix|
    it "counts #{suffix.inspect}-suffixed signups against the same limit" do
      5.times do
        post "#{user_registration_path}#{suffix}", params: signup_params
        expect(response).not_to have_http_status(:too_many_requests)
      end

      post "#{user_registration_path}#{suffix}", params: signup_params

      expect(response).to have_http_status(:too_many_requests)
      expect(request.env['rack.attack.matched']).to eq('registrations/ip')
    end
  end
end
