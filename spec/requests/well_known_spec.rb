# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Apple App Site Association', type: :request do
  it 'serves the AASA as public JSON (Apple rejects redirects and other content types)' do
    get '/.well-known/apple-app-site-association'

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('application/json')

    details = response.parsed_body.dig('applinks', 'details')
    expect(details.first['appIDs'].first).to end_with('.Spot2fish.Spot2fish')
    expect(details.first['paths']).to include('/spots/*', '/posts/*', '/users/confirmation*')
  end

  it 'prefixes the appID with the configured Apple Team ID (universal links associate in production)' do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('APPLE_TEAM_ID').and_return('ABCDE12345')

    get '/.well-known/apple-app-site-association'

    app_id = response.parsed_body.dig('applinks', 'details').first['appIDs'].first
    expect(app_id).to eq('ABCDE12345.Spot2fish.Spot2fish')
  end

  it 'falls back to the TEAMID placeholder when the Team ID is unconfigured' do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('APPLE_TEAM_ID').and_return(nil)
    allow(Rails.application.credentials).to receive(:dig).and_call_original
    allow(Rails.application.credentials).to receive(:dig).with(:apple, :team_id).and_return(nil)

    get '/.well-known/apple-app-site-association'

    app_id = response.parsed_body.dig('applinks', 'details').first['appIDs'].first
    expect(app_id).to eq('TEAMID.Spot2fish.Spot2fish')
  end
end
