# frozen_string_literal: true

require 'rails_helper'

# GET /up is the liveness probe for uptime monitors and the platform. It has to
# answer an anonymous caller directly: no sign-in redirect, no terms gate.
RSpec.describe 'Health check', type: :request do
  it 'routes /up to the Rails health controller' do
    expect(Rails.application.routes.recognize_path('/up'))
      .to eq(controller: 'rails/health', action: 'show')
    expect(rails_health_check_path).to eq('/up')
  end

  it 'answers an anonymous GET /up with 200' do
    get '/up'

    expect(response).to have_http_status(:ok)
  end

  it 'does not redirect an anonymous visitor to sign-in' do
    get '/up'

    expect(response).not_to be_redirect
    expect(response.headers['Location']).to be_nil
  end

  it 'is not listed in the sitemap and is disallowed in robots.txt' do
    get '/sitemap.xml'
    expect(response.body).not_to match(%r{/up</loc>})

    robots = Rails.public_path.join('robots.txt').read
    expect(robots).to match(%r{^Disallow: /up$})
  end
end
