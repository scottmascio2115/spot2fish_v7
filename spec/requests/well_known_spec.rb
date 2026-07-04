# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Apple App Site Association', type: :request do
  it 'serves the AASA as public JSON (Apple rejects redirects and other content types)' do
    get '/.well-known/apple-app-site-association'

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('application/json')

    details = response.parsed_body.dig('applinks', 'details')
    expect(details.first['appIDs'].first).to end_with('.com.spot2fish.ios')
    expect(details.first['paths']).to include('/spots/*', '/posts/*', '/users/confirmation*')
  end
end
