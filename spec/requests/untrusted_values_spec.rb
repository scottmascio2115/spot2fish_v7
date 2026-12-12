# frozen_string_literal: true

require 'rails_helper'

# Values that reach a page or a query from somewhere the app does not control.
RSpec.describe 'Untrusted values', type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  # `strategy` holds text generated for a spot by an earlier version of the
  # app. It is stored markup, so it is rendered through the sanitizer.
  describe 'stored spot strategy text' do
    let(:spot) { create(:spot, users: [user]) }

    it 'keeps harmless formatting and drops scripts, handlers and script URLs' do
      spot.update_column(:strategy, <<~HTML)
        <b>Fish the outgoing tide</b><script>window.pwned = 1</script>
        <img src="x" onerror="window.pwned = 2"><a href="javascript:window.pwned = 3">tips</a>
      HTML

      get spot_path(spot)

      expect(response.body).to include('<b>Fish the outgoing tide</b>')
      expect(response.body).not_to include('window.pwned = 1</script>')
      expect(response.body).not_to include('onerror')
      expect(response.body).not_to include('javascript:window.pwned')
    end

    it 'renders a spot with no strategy' do
      get spot_path(spot)

      expect(response).to have_http_status(:ok)
    end
  end

  # Float() accepts '1e400' (Infinity); such a reference point used to be
  # written into the distance query. Now it is treated as no point at all.
  describe 'a reference point that is not on the globe' do
    before { create(:spot, :public, users: [create(:user)], lat: 27.5, long: -82.5) }

    ['1e400', '-1e400', '91', '-91'].each do |latitude|
      it "is ignored for latitude #{latitude} on Discover and the public spots feed" do
        get discover_path(lat: latitude, lng: '-82.5')
        expect(response).to have_http_status(:ok)

        get feed_path(type: 'public_spots', lat: latitude, lng: '-82.5')
        expect(response).to have_http_status(:ok)
      end
    end

    it 'is ignored for a longitude out of range' do
      get discover_path(lat: '27.5', lng: '1e400')

      expect(response).to have_http_status(:ok)
    end

    it 'ignores coordinates sent as arrays' do
      get discover_path(lat: ['27.5'], lng: ['-82.5'])

      expect(response).to have_http_status(:ok)
    end

    it 'still finds spots near a real point' do
      get discover_path(lat: '27.5', lng: '-82.5')

      expect(response.body).to include('m3-spot-card')
    end

    it 'parses only points on the globe' do
      expect(ReferencePoint.parse('27.5', '-82.5')).to eq(lat: 27.5, lng: -82.5)
      expect(ReferencePoint.parse('90', '180')).to eq(lat: 90.0, lng: 180.0)
      [%w[1e400 0], %w[0 -1e400], %w[90.01 0], %w[0 180.5], %w[NaN 0], %w[Infinity 0], ['abc', '0'], [nil, '0'],
       [['1'], '0'], ['', '']].each do |lat, lng|
        expect(ReferencePoint.parse(lat, lng)).to be_nil
      end
    end
  end
end
