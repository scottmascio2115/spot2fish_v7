# frozen_string_literal: true

require 'rails_helper'

# Every anonymous/crawlable page should give visitors a path to sign up, so no
# SEO traffic lands without a conversion CTA.
RSpec.describe 'Public pages signup CTA', type: :request do
  it 'renders a "Get started free" account CTA on every public page' do
    spot = create(:spot, :public, name: 'Cta Test Lake', state: 'Ohio')
    create(:fish, name: 'Largemouth Bass', water_type: 'freshwater')

    paths = [
      public_spots_path,
      public_spot_path(spot.slug),
      public_spots_state_path('ohio'),
      fish_index_path,
      fish_page_path('largemouth-bass'),
      fishing_spot_finder_path,
      faq_path,
      best_times_to_fish_path,
      '/fish/does-not-exist' # branded 404
    ]

    paths.each do |path|
      get path
      expect(response.body).to include('Get started free'),
                               "expected a signup CTA on #{path}"
      expect(response.body).to include("href=\"#{root_path}\"")
    end
  end

  it 'swaps the topbar auth links for an app link once signed in' do
    get public_spots_map_path
    expect(response.body).to include('Log in')
    expect(response.body).to include('Get started')

    sign_in create(:user)

    get public_spots_map_path
    expect(response.body).not_to include('Log in')
    expect(response.body).to include('Open app')
  end
end
