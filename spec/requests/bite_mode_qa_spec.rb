# frozen_string_literal: true

require 'rails_helper'

# QA's independent checks for bite mode (S2F-039): the cases the developer's
# spec does not pin down, chiefly a spot with two owners, where everything in
# a session must stay per angler.
RSpec.describe 'Bite mode (QA)', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
  let(:user) { create(:user) }
  let(:partner) { create(:user) }
  let(:shared) { create(:spot, users: [user, partner], name: 'Shared Slough', lat: 29.987654, long: -81.123456) }
  let(:bass) { Fish.find_or_create_by!(name: 'Largemouth Bass') }
  let(:gill) { Fish.find_or_create_by!(name: 'Bluegill') }
  let(:start) { Time.zone.local(2026, 6, 1, 6, 0, 0) }

  around { |example| travel_to(start) { example.run } }

  def bite_params(fish, spot: shared, since: start.to_i)
    { spot_id: spot.id, since: since, fish_id: fish.id }
  end

  context 'with a spot that has two owners' do
    it 'shows the Bite mode button to a co-owner and opens the page for them' do
      sign_in partner

      get spot_path(shared)
      expect(response.body).to include(bite_catches_path(spot_id: shared.id))

      get bite_catches_path(spot_id: shared.id)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.at_css('h1').text).to include('Shared Slough')
    end

    it 'keeps the tally to the signed-in angler' do
      create(:catch, user: partner, spot: shared, fish: gill, created_at: start + 1.second)
      sign_in user
      travel 5.seconds

      post bite_catches_path, params: bite_params(bass), headers: turbo

      expect(response.body).to include('1 Largemouth Bass this session')
      expect(response.body).not_to include('Bluegill')
    end

    it "takes the bait from the angler's own catches, not the co-owner's" do
      create(:catch, user: user, spot: shared, fish: gill, caught_at: 2.days.ago, bait_used: 'My jig')
      create(:catch, user: partner, spot: shared, fish: gill, caught_at: 1.hour.ago, bait_used: 'Their spoon')
      sign_in user

      post bite_catches_path, params: bite_params(bass), headers: turbo

      expect(user.catches.order(:id).last.bait_used).to eq('My jig')
    end

    it "never lets Undo delete the co-owner's newer catch" do
      mine = create(:catch, user: user, spot: shared, fish: bass, created_at: start + 1.second)
      theirs = create(:catch, user: partner, spot: shared, fish: gill, created_at: start + 2.seconds)
      sign_in user
      travel 5.seconds

      delete bite_last_catches_path, params: { spot_id: shared.id, since: start.to_i }, headers: turbo

      expect(Catch.exists?(theirs.id)).to be(true)
      expect(Catch.exists?(mine.id)).to be(false)
    end

    it "does not treat the co-owner's fish a second ago as the angler's double tap" do
      create(:catch, user: partner, spot: shared, fish: bass, created_at: 1.second.ago)
      sign_in user

      expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.to change(Catch, :count).by(1)
    end
  end

  it 'Undo leaves a newer catch at another of my spots alone' do
    sign_in user
    other = create(:spot, users: [user])
    here = create(:catch, user: user, spot: shared, fish: bass, created_at: start + 1.second)
    elsewhere = create(:catch, user: user, spot: other, fish: gill, created_at: start + 2.seconds)
    travel 5.seconds

    delete bite_last_catches_path, params: { spot_id: shared.id, since: start.to_i }, headers: turbo

    expect(Catch.exists?(elsewhere.id)).to be(true)
    expect(Catch.exists?(here.id)).to be(false)
  end

  it 'logs a second fish of the same species once 3 seconds have passed exactly' do
    sign_in user
    post bite_catches_path, params: bite_params(bass), headers: turbo
    travel 3.seconds

    expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.to change(Catch, :count).by(1)
    expect(response.body).to include('2 Largemouth Bass this session')
  end

  it 'answers 404, not an error, when no species is sent' do
    sign_in user

    expect do
      post bite_catches_path, params: { spot_id: shared.id, since: start.to_i }, headers: turbo
    end.not_to change(Catch, :count)
    expect(response).to have_http_status(:not_found)
  end

  it 'escapes a species name in the buttons and the tally' do
    sign_in user
    odd = create(:fish, name: '<img src=x onerror=alert(1)> Gar')
    create(:catch, user: user, spot: shared, fish: odd, created_at: 1.day.ago)

    get bite_catches_path(spot_id: shared.id)
    expect(response.body).not_to include('<img src=x')

    post bite_catches_path, params: bite_params(odd), headers: turbo
    expect(response.body).to include('1 &lt;img src=x onerror=alert(1)&gt; Gar this session')
    expect(response.body).not_to include('<img src=x')
  end

  it 'renders in the iOS app without the spot coordinates' do
    sign_in user

    get bite_catches_path(spot_id: shared.id), headers: { 'User-Agent' => native_ua }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Shared Slough')
    expect(response.body).not_to include('29.98')
    expect(response.body).not_to include('-81.12')
  end

  it 'breaks a tie at the spot by the count anywhere before the name' do
    sign_in user
    other = create(:spot, users: [user])
    alpha = create(:fish, name: 'Alpha Tie')
    zulu = create(:fish, name: 'Zulu Tie')
    create(:catch, user: user, spot: shared, fish: alpha)
    create(:catch, user: user, spot: shared, fish: zulu)
    create_list(:catch, 3, user: user, spot: other, fish: zulu)

    expect(BiteModeSpecies.for(user, shared).map(&:name).first(2)).to eq(['Zulu Tie', 'Alpha Tie'])
  end

  it 'ranks by the count at the spot before the count anywhere' do
    sign_in user
    other = create(:spot, users: [user])
    alpha = create(:fish, name: 'Alpha Rank')
    zulu = create(:fish, name: 'Zulu Rank')
    create_list(:catch, 2, user: user, spot: shared, fish: alpha)
    create(:catch, user: user, spot: shared, fish: zulu)
    create_list(:catch, 5, user: user, spot: other, fish: zulu)

    get bite_catches_path(spot_id: shared.id)

    names = response.parsed_body.css('form button').map { |b| b.text.strip }
    expect(names.index('Alpha Rank')).to be < names.index('Zulu Rank')
  end
end
