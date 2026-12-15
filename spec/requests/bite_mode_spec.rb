# frozen_string_literal: true

require 'rails_helper'

# Bite mode (S2F-039): pick a spot once, then one tap per fish.
RSpec.describe 'Bite mode', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
  let(:user) { create(:user) }
  let(:spot) { create(:spot, users: [user], name: 'Dawn Cove', lat: 27.123456, long: -82.654321) }
  let(:bass) { Fish.find_or_create_by!(name: 'Largemouth Bass') }
  let(:gill) { Fish.find_or_create_by!(name: 'Bluegill') }
  let(:start) { Time.zone.local(2026, 6, 1, 6, 0, 0) }

  around { |example| travel_to(start) { example.run } }

  def bite_params(fish, since: start.to_i, spot_id: spot.id)
    { spot_id: spot_id, since: since, fish_id: fish.id }
  end

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:bite_mode, anything).and_return(false)
  end

  describe 'entry point on the spot page' do
    it 'spot page shows the Bite mode button only to the owner' do
      sign_in user
      get spot_path(spot)
      expect(response.body).to include('Bite mode')
      expect(response.body).to include(bite_catches_path(spot_id: spot.id))

      public_spot = create(:spot, :public, users: [create(:user)])
      get spot_path(public_spot)
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Bite mode')
    end

    it 'hides the button when bite_mode is off' do
      flag_off!
      sign_in user

      get spot_path(spot)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Bite mode')
      expect(response.body).not_to include('/catches/bite')
    end
  end

  context 'when signed in as the spot owner' do
    before { sign_in user }

    describe 'GET /catches/bite' do
      it 'renders the species buttons for an own spot' do
        create_list(:catch, 2, user: user, spot: spot, fish: gill, created_at: 1.hour.ago)
        bass
        Fish.find_or_create_by!(name: 'Black Crappie')
        Fish.find_or_create_by!(name: 'Walleye')

        get bite_catches_path(spot_id: spot.id)

        expect(response).to have_http_status(:ok)
        page = response.parsed_body
        expect(page.at_css('h1').text).to include('Dawn Cove')
        species = page.css('.m3-bite-mode__species button').map { |button| button.text.strip }
        expect(species).to eq(['Bluegill', 'Largemouth Bass', 'Black Crappie'])
        expect(page.css('form[action="/catches/bite"] select[name=fish_id] option').size).to eq(Fish.count)
        expect(page.at_css('#bite_tally').text).to include('No fish yet this session')
        expect(page.css("input[name=since][value='#{start.to_i}']")).not_to be_empty
        expect(page.css('.m3-bite-mode__species button[data-turbo-submits-with]')).not_to be_empty
        expect(response.body).not_to include('Undo last')
      end

      it 'never prints the spot coordinates' do
        get bite_catches_path(spot_id: spot.id)

        expect(response.body).not_to include('27.12')
        expect(response.body).not_to include('-82.65')
      end

      it 'carries a valid since back into the tally' do
        create(:catch, user: user, spot: spot, fish: bass, created_at: start - 10.minutes)
        create(:catch, user: user, spot: spot, fish: bass, created_at: start - 1.minute)

        get bite_catches_path(spot_id: spot.id, since: (start - 5.minutes).to_i)

        expect(response.body).to include('1 Largemouth Bass this session')
        expect(response.body).to include('Undo last')
      end

      it 'starts the session now when since is too old' do
        create(:catch, user: user, spot: spot, fish: bass, created_at: start - 1.minute)

        get bite_catches_path(spot_id: spot.id, since: (start - 25.hours).to_i)

        expect(response.body).to include('No fish yet this session')
      end
    end

    describe 'POST /catches/bite' do
      it 'POST logs a private catch with now, the species and the last bait at the spot' do
        create(:catch, user: user, spot: spot, fish: gill, caught_at: 2.days.ago, bait_used: 'Crankbait')
        create(:catch, user: user, spot: spot, fish: gill, caught_at: 1.day.ago, bait_used: nil)

        expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.to change(Catch, :count).by(1)

        logged = user.catches.order(:created_at, :id).last
        expect(logged).to have_attributes(spot: spot, fish: bass, caught_at: Time.current, public: false,
                                          bait_used: 'Crankbait')
      end

      it 'marks the catch as logged via bite mode' do
        post bite_catches_path, params: bite_params(bass).merge(logged_via: 'form'), headers: turbo

        expect(user.catches.sole.logged_via).to eq('bite_mode')
      end

      # S2F-040 QA: the iOS shell (:app variant) logs through the same action.
      it 'marks the catch as logged via bite mode from the native app too' do
        post bite_catches_path, params: bite_params(bass), headers: turbo.merge('User-Agent' => native_ua)

        expect(user.catches.sole.logged_via).to eq('bite_mode')
      end

      it 'a double tap leaves a single bite-mode catch' do
        2.times { post bite_catches_path, params: bite_params(bass), headers: turbo }

        expect(user.catches.pluck(:logged_via)).to eq(%w[bite_mode])
      end

      it 'leaves bait blank when no catch at the spot had one' do
        post bite_catches_path, params: bite_params(bass), headers: turbo

        expect(user.catches.last.bait_used).to be_nil
      end

      it 'ignores caught_at, bait_used and public sent by the client' do
        post bite_catches_path, params: bite_params(bass).merge(caught_at: '2020-01-01', bait_used: 'Lie',
                                                                public: '1'), headers: turbo

        expect(user.catches.last).to have_attributes(caught_at: Time.current, bait_used: nil, public: false)
      end

      it 'answers with a turbo stream that replaces the tally' do
        post bite_catches_path, params: bite_params(bass), headers: turbo
        travel 5.seconds
        post bite_catches_path, params: bite_params(bass), headers: turbo
        travel 5.seconds

        post bite_catches_path, params: bite_params(gill), headers: turbo

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(response.body).to include('<turbo-stream action="replace" target="bite_tally">')
        expect(response.body).to include('2 Largemouth Bass, 1 Bluegill this session')
        expect(response.body).to include('<turbo-stream action="prepend" target="flash">')
        expect(response.body).to include('Logged Bluegill.')
        expect(response.body).to include('Undo last')
      end

      it 'redirects an HTML request back to bite mode with a notice' do
        post bite_catches_path, params: bite_params(bass)

        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i))
        expect(flash[:notice]).to eq('Logged Largemouth Bass.')
      end

      it 'redirects the iOS app back to bite mode too' do
        post bite_catches_path, params: bite_params(bass), headers: turbo.merge('User-Agent' => native_ua)

        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i))
      end

      it 'Other logs the chosen species' do
        rare = create(:fish, name: 'Rare Sturgeon')

        post bite_catches_path, params: bite_params(rare), headers: turbo

        expect(user.catches.last.fish).to eq(rare)
        expect(response.body).to include('1 Rare Sturgeon this session')
      end

      it 'logged catches are private' do
        post bite_catches_path, params: bite_params(bass), headers: turbo
        logged = user.catches.last

        expect(logged.public).to be(false)
        expect(Catch.shared_publicly).not_to include(logged)
        sign_in create(:user)
        get catch_path(logged)
        expect(response).to redirect_to(spots_path)
      end

      it 'a repeat tap within 3 seconds logs one catch' do
        post bite_catches_path, params: bite_params(bass), headers: turbo
        travel 2.seconds

        expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.not_to change(Catch, :count)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('1 Largemouth Bass this session')
        expect(response.body).not_to include('Logged Largemouth Bass.')

        travel 2.seconds
        expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.to change(Catch, :count).by(1)
      end

      it 'counts the session from 24 hours ago when since is missing' do
        create(:catch, user: user, spot: spot, fish: gill, created_at: start - 23.hours)
        create(:catch, user: user, spot: spot, fish: gill, created_at: start - 25.hours)

        post bite_catches_path, params: bite_params(bass, since: nil), headers: turbo

        expect(response.body).to include('1 Bluegill, 1 Largemouth Bass this session')
      end

      it 'answers 404 for a missing species and writes nothing' do
        expect do
          post bite_catches_path, params: { spot_id: spot.id, since: start.to_i, fish_id: 0 }, headers: turbo
        end.not_to change(Catch, :count)
        expect(response).to have_http_status(:not_found)
      end
    end

    describe 'DELETE /catches/bite/last' do
      it 'undo deletes the newest session catch only' do
        before_session = create(:catch, user: user, spot: spot, fish: bass, created_at: start - 1.minute)
        first = create(:catch, user: user, spot: spot, fish: bass, created_at: start + 1.second)
        newest = create(:catch, user: user, spot: spot, fish: gill, created_at: start + 2.seconds)
        travel 5.seconds

        delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i }, headers: turbo

        expect(Catch.exists?(newest.id)).to be(false)
        expect(Catch.exists?(first.id)).to be(true)
        expect(Catch.exists?(before_session.id)).to be(true)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('1 Largemouth Bass this session')
        expect(response.body).to include('Removed the last catch.')
      end

      it 'undo with an empty session deletes nothing' do
        create(:catch, user: user, spot: spot, fish: bass, created_at: start - 1.minute)

        expect do
          delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i }, headers: turbo
        end.not_to change(Catch, :count)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('No fish yet this session')
        expect(response.body).not_to include('Removed the last catch.')
      end

      it 'redirects an HTML request back to bite mode' do
        create(:catch, user: user, spot: spot, fish: bass, created_at: start)

        delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i }

        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i))
        expect(flash[:notice]).to eq('Removed the last catch.')
      end
    end
  end

  describe 'refusals' do
    let(:stranger) { create(:user) }
    let(:their_public) { create(:spot, :public, users: [stranger]) }
    let(:their_private) { create(:spot, users: [stranger]) }

    it 'refuses another angler\'s spot (public and private) with 404 and no catch' do
      sign_in user
      theirs = create(:catch, user: stranger, spot: their_public, fish: bass, created_at: start)

      [their_public.id, their_private.id, 0, nil].each do |spot_id|
        get bite_catches_path(spot_id: spot_id)
        expect(response).to have_http_status(:not_found), "GET with spot #{spot_id.inspect}"

        expect do
          post bite_catches_path, params: bite_params(bass, spot_id: spot_id), headers: turbo
        end.not_to change(Catch, :count)
        expect(response).to have_http_status(:not_found)

        expect do
          delete bite_last_catches_path, params: { spot_id: spot_id, since: start.to_i }, headers: turbo
        end.not_to change(Catch, :count)
        expect(response).to have_http_status(:not_found)
      end
      expect(Catch.exists?(theirs.id)).to be(true)
    end

    it 'redirects a signed-out visitor to sign in' do
      get bite_catches_path(spot_id: spot.id)
      expect(response).to redirect_to(new_user_session_path)

      expect { post bite_catches_path, params: bite_params(bass) }.not_to change(Catch, :count)
      expect(response).to redirect_to(new_user_session_path)

      delete bite_last_catches_path, params: { spot_id: spot.id }
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'sends a user without terms to the EULA page' do
      user.update_column(:agreed_to_terms, false)
      sign_in user

      expect { post bite_catches_path, params: bite_params(bass) }.not_to change(Catch, :count)

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')
    end

    it 'refuses a suspended poster' do
      3.times { create(:report, reportable: create(:post, user: user)) }
      sign_in user

      expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.not_to change(Catch, :count)
      expect(response.body).to include('under review')

      expect { post bite_catches_path, params: bite_params(bass) }.not_to change(Catch, :count)
      expect(response).to redirect_to(feed_path)
    end

    it '404s every route when bite_mode is off' do
      flag_off!
      sign_in user
      create(:catch, user: user, spot: spot, fish: bass, created_at: start)

      get bite_catches_path(spot_id: spot.id)
      expect(response).to have_http_status(:not_found)

      expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.not_to change(Catch, :count)
      expect(response).to have_http_status(:not_found)

      expect do
        delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i }, headers: turbo
      end.not_to change(Catch, :count)
      expect(response).to have_http_status(:not_found)
    end
  end
end
