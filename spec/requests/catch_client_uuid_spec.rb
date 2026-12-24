# frozen_string_literal: true

require 'rails_helper'

# S2F-200: a phone on weak signal names each fish with a UUID and sends it
# again until the server says it has it. The server half: one catch per angler
# and UUID, JSON answers on the bite-mode and catch form routes, and undo by
# UUID. No page sends any of this yet (S2F-201, S2F-203).
RSpec.describe 'Catches named by the phone (client_uuid)', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:json) { { 'Accept' => 'application/json' } }
  let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
  let(:user) { create(:user) }
  let(:spot) { create(:spot, users: [user], name: 'Dawn Cove', lat: 27.123456, long: -82.654321) }
  let(:bass) { Fish.find_or_create_by!(name: 'Largemouth Bass') }
  let(:gill) { Fish.find_or_create_by!(name: 'Bluegill') }
  let(:start) { Time.zone.local(2026, 6, 1, 6, 0, 0) }
  let(:uuid) { '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11' }
  let(:other_uuid) { '5d3c1f9a-2b7e-4e0b-8a44-c1d2e3f4a5b6' }
  let(:already_saved_notice) { 'This catch was already saved. Open it to make changes.' }

  around { |example| travel_to(start) { example.run } }

  def bite_params(**overrides)
    { client_uuid: uuid, angler_id: user.id, spot_id: spot.id, fish_id: bass.id, since: start.to_i }.merge(overrides)
  end

  def form_params(top = {}, **fields)
    { client_uuid: uuid, angler_id: user.id,
      catch: { fish_id: bass.id, spot_id: spot.id, caught_at: start.iso8601 }.merge(fields) }.merge(top)
  end

  def bite(headers: json, **) = post(bite_catches_path, params: bite_params(**), headers: headers)

  def form(top = {}, headers: json, **) = post(catches_path, params: form_params(top, **), headers: headers)

  def undo(headers: json, **overrides)
    delete bite_last_catches_path,
           params: { client_uuid: uuid, angler_id: user.id, spot_id: spot.id, since: start.to_i }.merge(overrides),
           headers: headers
  end

  def suspend!(angler) = 3.times { create(:report, reportable: create(:post, user: angler)) }

  def body = response.parsed_body

  def tally = Nokogiri::HTML5.fragment(body['tally_html'])

  def last_action = tally.at_css('.m3-bite-mode__last-action')&.text

  def expect_answer(result, named: uuid)
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('application/json')
    expect(body).to include('client_uuid' => named, 'result' => result)
    expect(body).not_to have_key('error')
  end

  def expect_refusal(status, error, named: uuid)
    expect([response.status, response.media_type]).to eq([Rack::Utils.status_code(status), 'application/json'])
    expected = { 'client_uuid' => named, 'error' => error }
    expected['messages'] = [a_kind_of(String)] if error == 'invalid'
    expect(body).to match(expected)
  end

  def flag_off!(name)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(name, anything).and_return(false)
  end

  def with_forgery_protection
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  describe 'a repeated uuid logs one catch and answers already_saved (bite mode, form JSON, form HTML)' do
    before { sign_in user }

    it 'bite mode' do
      bite
      expect_answer('saved')
      expect(user.catches.sole).to have_attributes(client_uuid: uuid, spot: spot, fish: bass, public: false,
                                                   logged_via: 'bite_mode', sent_late: false, caught_at: start)

      travel 1.minute
      expect { bite }.not_to change(Catch, :count)
      expect_answer('already_saved')
      expect(tally.at_css('.m3-bite-mode__summary').text).to eq('1 Largemouth Bass this session')
    end

    it 'form JSON' do
      form(weight: '3.5', public: '1')
      expect_answer('saved')
      expect(body.keys).to contain_exactly('client_uuid', 'result')
      expect(user.catches.sole).to have_attributes(client_uuid: uuid, spot: spot, weight: 3.5, public: true,
                                                   logged_via: nil, sent_late: false, caught_at: start)

      expect { form(weight: '9') }.not_to change(Catch, :count)
      expect_answer('already_saved')
      expect(user.catches.sole.weight).to eq(3.5)
    end

    it 'form HTML' do
      form(headers: {})
      expect(flash[:notice]).to eq('Catch was successfully logged.')
      expect(user.catches.sole.client_uuid).to eq(uuid)

      expect { form(headers: {}, weight: '9') }.not_to change(Catch, :count)
      expect(response).to redirect_to(catches_path)
      expect(flash[:notice]).to eq(already_saved_notice)
      expect(user.catches.sole.weight).not_to eq(9)
    end

    it 'form Turbo Stream, which shows the saved catch with its PB chip and announces nothing' do
      create(:catch, user: user, spot: spot, fish: bass, weight: 2, length: nil)
      form(headers: turbo, weight: '5')
      saved = user.catches.find_by!(client_uuid: uuid)
      expect(response.body).to include('New personal best')

      expect { form(headers: turbo, weight: '5') }.not_to change(Catch, :count)
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include(already_saved_notice, "catch_#{saved.id}",
                                       'aria-label="Personal best Largemouth Bass"')
      expect(response.body).not_to include('New personal best')
    end

    # S2F-162 (flag catch_share_link): the repeat's card is the one the page keeps.
    it 'form Turbo Stream, which keeps the Share button on a public catch' do
      user.update!(birthdate: 30.years.ago.to_date)
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:catch_share_link, anything).and_return(true)
      share_button = 'aria-label="Share Largemouth Bass"'
      form(headers: turbo, public: '1')
      expect(response.body).to include(share_button)

      expect { form(headers: turbo, public: '1') }.not_to change(Catch, :count)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include(already_saved_notice, "catch_#{user.catches.sole.id}", share_button)
    end

    it 'the form in the iOS app' do
      native = turbo.merge('User-Agent' => native_ua)
      form(headers: native)

      expect { form(headers: native) }.not_to change(Catch, :count)
      # The shell closes the form, reloads the logbook and shows the notice param.
      expect(response).to redirect_to(turbo_refresh_historical_location_url(notice: already_saved_notice))
    end

    it 'reads two spellings of one uuid as the same fish and names it in lower case' do
      bite(client_uuid: uuid.upcase)
      expect_answer('saved')

      expect { bite }.not_to change(Catch, :count)
      expect_answer('already_saved')
    end

    it 'is recognised across bite mode and the form' do
      bite

      expect { form }.not_to change(Catch, :count)
      expect_answer('already_saved')
    end

    it 'is confirmed even when everything else in the repeat has gone bad' do
      bite

      bite(spot_id: 0, fish_id: 0, caught_at: 'nonsense')
      expect_answer('already_saved')
      expect(body).not_to have_key('tally_html')
      post catches_path, params: { client_uuid: uuid, angler_id: user.id }, headers: json
      expect_answer('already_saved')
    end
  end

  # Real rows and two connections: inside the suite's usual transaction the
  # threads would share one connection and could never race.
  describe 'at the same moment', :without_transaction do
    self.use_transactional_tests = false

    after do
      user.catches.destroy_all
      spot.destroy!
      user.destroy!
      bass.destroy!
    end

    # The first two "already saved?" questions wait for each other, so both
    # are answered no before either saves: only the unique index is left.
    def hold_both_at_the_lookup
      barrier = Concurrent::CyclicBarrier.new(2)
      asked = Concurrent::AtomicFixnum.new
      allow(ClientCatch).to receive(:find).and_wrap_original do |original, *args|
        original.call(*args).tap { barrier.wait(10) if asked.increment <= 2 }
      end
    end

    def signed_in_device
      ActionDispatch::Integration::Session.new(Rails.application).tap do |device|
        device.post user_session_path, params: { user: { email: user.email, password: 'password' } }
      end
    end

    def race
      hold_both_at_the_lookup
      devices = Array.new(2) { signed_in_device }
      devices.map { |device| Thread.new { yield device } }.each(&:join)
      devices.map(&:response)
    end

    it 'two simultaneous requests with one uuid log one catch' do
      params = bite_params

      answers = race { |device| device.post bite_catches_path, params: params, headers: json }

      expect(answers.map(&:status)).to eq([200, 200])
      expect(answers.map { |answer| answer.parsed_body['result'] }).to contain_exactly('saved', 'already_saved')
      expect(user.catches.pluck(:client_uuid)).to eq([uuid])
    end

    it 'two simultaneous form requests log one catch' do
      params = form_params

      answers = race { |device| device.post catches_path, params: params }

      expect(answers.map { |answer| answer.request.flash[:notice] })
        .to contain_exactly('Catch was successfully logged.', already_saved_notice)
      expect(user.catches.pluck(:client_uuid)).to eq([uuid])
    end
  end

  it 'a duplicate that is not about the uuid is still an error' do
    sign_in user
    allow(WantToTry).to receive(:clear_for_catch!).and_raise(ActiveRecord::RecordNotUnique.new('another index'))

    expect { form({ client_uuid: nil }, headers: {}) }.to raise_error(ActiveRecord::RecordNotUnique, 'another index')
  end

  it 'a repeat is confirmed after the poster is suspended' do
    sign_in user
    bite
    suspend!(user)

    bite
    expect_answer('already_saved')
    form
    expect_answer('already_saved')
    form(headers: {})
    expect(flash[:notice]).to eq(already_saved_notice)
    expect(user.catches.count).to eq(1)
  end

  it "another angler's uuid is independent" do
    first = create(:catch, user: create(:user), client_uuid: uuid)
    sign_in user

    bite

    expect_answer('saved')
    expect(Catch.where(client_uuid: uuid).pluck(:user_id)).to contain_exactly(first.user_id, user.id)
    expect(response.body).not_to include(first.fish.name)
  end

  context 'when signed in' do
    before { sign_in user }

    it 'two uuids for one species in the same second log two private catches' do
      bite(caught_at: (start - 2.seconds).iso8601)
      bite(client_uuid: other_uuid, caught_at: (start - 1.second).iso8601)

      expect_answer('saved', named: other_uuid)
      expect(user.catches.order(:caught_at).pluck(:client_uuid, :caught_at, :public, :logged_via))
        .to eq([[uuid, start - 2.seconds, false, 'bite_mode'], [other_uuid, start - 1.second, false, 'bite_mode']])
      expect(tally.at_css('.m3-bite-mode__summary').text).to eq('2 Largemouth Bass this session')
    end

    it 'a request without a uuid keeps the three-second double-tap rule' do
      bite
      travel 2.seconds

      # Bite mode reads a UUID on JSON requests only, so a page's form that
      # carries one is still a double tap.
      expect { bite(headers: turbo, client_uuid: other_uuid) }.not_to change(Catch, :count)
      expect { bite(headers: turbo, client_uuid: nil) }.not_to change(Catch, :count)
      travel 2.seconds
      expect { bite(headers: turbo, client_uuid: other_uuid) }.to change(Catch, :count).by(1)
      expect(user.catches.order(:id).last).to have_attributes(client_uuid: nil, caught_at: Time.current)
    end

    describe 'times' do
      it 'keeps the tap time' do
        bite(caught_at: '2026-05-31T22:15:30.250-04:00')

        expect_answer('saved')
        expect(user.catches.sole.caught_at).to eq(Time.utc(2026, 6, 1, 2, 15, 30.25r))
      end

      it 'a future time becomes now' do
        bite(caught_at: (start + 1.minute).iso8601)
        form({ client_uuid: other_uuid, late: '1' }, caught_at: (start + 1.day).iso8601)

        expect(user.catches.pluck(:caught_at)).to eq([start, start])
      end

      it 'exactly 7 days is kept, older is refused as too_old' do
        bite(caught_at: (start - 7.days).iso8601)
        expect_answer('saved')
        expect(user.catches.sole.caught_at).to eq(start - 7.days)

        expect { bite(client_uuid: other_uuid, caught_at: (start - 7.days - 1.second).iso8601) }
          .not_to change(Catch, :count)
        expect_refusal(:unprocessable_content, 'too_old', named: other_uuid)
        expect { form({ client_uuid: other_uuid, late: '1' }, caught_at: (start - 7.days - 1.second).iso8601) }
          .not_to change(Catch, :count)
        expect_refusal(:unprocessable_content, 'too_old', named: other_uuid)
      end

      it 'a form catch from last year still saves when it is not late' do
        form(caught_at: (start - 1.year).iso8601)
        expect_answer('saved')
        form({ client_uuid: other_uuid }, headers: {}, caught_at: (start - 1.year).iso8601)

        expect(user.catches.pluck(:caught_at)).to eq([start - 1.year, start - 1.year])
      end

      it 'late=1 marks sent_late and keeps logged_via' do
        bite(late: '1', caught_at: (start - 1.hour).iso8601)
        form({ client_uuid: other_uuid, late: '1', from: 'spot_patterns' }, caught_at: (start - 2.hours).iso8601)

        expect(user.catches.order(:id).pluck(:sent_late, :logged_via, :caught_at))
          .to eq([[true, 'bite_mode', start - 1.hour], [true, 'spot_patterns', start - 2.hours]])
      end

      it 'anything but late=1 is not late, and a page form cannot say it is' do
        bite(late: '0')
        form({ client_uuid: other_uuid, late: '1' }, headers: {}, caught_at: (start - 1.year).iso8601)

        expect(user.catches.order(:id).pluck(:sent_late, :caught_at))
          .to eq([[false, start], [false, start - 1.year]])
      end
    end

    it 'never takes client_uuid, sent_late or logged_via from catch[...]' do
      form({ client_uuid: nil }, headers: {}, client_uuid: uuid, sent_late: '1', logged_via: 'bite_mode')

      expect(user.catches.sole).to have_attributes(client_uuid: nil, sent_late: false, logged_via: nil)
    end

    it 'a page form with a malformed uuid is saved without one' do
      form({ client_uuid: 'not-a-uuid' }, headers: {})

      expect(response).to redirect_to(catches_path)
      expect(user.catches.sole.client_uuid).to be_nil
    end

    it 'saves the bait the phone sent, else the recent one' do
      bite(bait: ' Spinnerbait ')
      bite(client_uuid: other_uuid)

      expect(user.catches.pluck(:bait_used)).to eq(%w[Spinnerbait Spinnerbait])
    end

    it 'answers the iOS app in JSON too, not with the redirect' do
      native = json.merge('User-Agent' => native_ua)
      bite(headers: native)
      expect_answer('saved')
      form({ client_uuid: other_uuid }, headers: native)
      expect_answer('saved', named: other_uuid)
      undo(headers: native)
      expect_answer('removed')
      expect(flash.to_h).to be_empty
    end

    it 'asks no page for angler_id: only a sent catch and an undo are read as JSON' do
      [catches_path, bite_catches_path(spot_id: spot.id)].each do |page|
        sign_in user # the refused request below never sends a session cookie
        get page, headers: json
        expect(response).to have_http_status(:not_acceptable)
      end
    end

    it 'turning bite_mode off strands no fish' do
      flag_off!(:bite_mode)

      bite
      expect_answer('saved')
      undo
      expect_answer('removed')
      expect(user.catches.reload).to be_empty
    end

    it 'puts no coordinates and no spot name in any answer' do
      bite
      answers = [response.body]
      bite
      answers << response.body
      undo
      answers << response.body
      form
      answers << response.body

      expect(answers.join).not_to match(/27\.12|82\.65|Dawn Cove/)
    end

    it 'a repeat sent after the 7-day limit is still confirmed, not refused as too_old' do
      bite(caught_at: (start - 6.days).iso8601)
      form({ client_uuid: other_uuid, late: '1' }, caught_at: (start - 6.days).iso8601)
      travel 2.days
      sign_in user

      expect { bite(caught_at: (start - 6.days).iso8601) }.not_to change(Catch, :count)
      expect_answer('already_saved')
      expect { form({ client_uuid: other_uuid, late: '1' }, caught_at: (start - 6.days).iso8601) }
        .not_to change(Catch, :count)
      expect_answer('already_saved', named: other_uuid)
    end

    it 'a co-owner of the spot logs their own fish there, even with the same uuid' do
      partner = create(:user)
      shared = create(:spot, users: [user, partner])
      create(:catch, user: partner, spot: shared, fish: bass, client_uuid: uuid)

      bite(spot_id: shared.id)

      expect_answer('saved')
      expect(tally.at_css('.m3-bite-mode__summary').text).to eq('1 Largemouth Bass this session')
      expect(shared.catches.pluck(:user_id)).to contain_exactly(partner.id, user.id)
    end

    it 'a photo sent as JSON is kept and moderated once', :photo_moderation do
      photo = -> { fixture_file_upload('sample.png', 'image/png') }

      form(photo: photo.call)
      expect_answer('saved')
      expect(user.catches.sole.photo).to be_attached
      form(photo: photo.call)
      expect_answer('already_saved')

      expect(ModeratePhotoJob).to have_been_enqueued.with('Catch', user.catches.sole.id, 'photo').once
    end

    describe "the same side effects as today's save, once" do
      let(:spot) { create(:spot, users: [user], name: 'Dawn Cove', want_to_try: true) }

      it 'a bite-mode save clears the Want to try mark and says so; the repeat does neither' do
        bite
        expect(spot.reload.want_to_try).to be(false)
        expect(last_action).to eq('Logged Largemouth Bass. First catch at a spot from your list!')

        spot.update!(want_to_try: true)
        bite
        expect_answer('already_saved')
        expect(spot.reload.want_to_try).to be(true)
        expect(last_action).to be_nil
      end

      it 'a form save clears the mark; the repeat does not' do
        form
        expect(spot.reload.want_to_try).to be(false)

        spot.update!(want_to_try: true)
        form
        expect_answer('already_saved')
        form(headers: {})
        expect(flash[:notice]).to eq(already_saved_notice)
        expect(spot.reload.want_to_try).to be(true)
      end

      it 'a refused save leaves the mark' do
        bite(caught_at: (start - 8.days).iso8601)
        expect_refusal(:unprocessable_content, 'too_old')
        form(weight: '-1')
        expect_refusal(:unprocessable_content, 'invalid')

        expect(spot.reload.want_to_try).to be(true)
      end

      it 'undo says it removed the catch, and says nothing when there was none' do
        bite
        undo
        expect(last_action).to eq('Removed the last catch.')
        undo
        expect(last_action).to be_nil
      end
    end

    describe 'undo by uuid' do
      it 'undo by uuid removes that catch, not the newest' do
        bite
        travel 5.seconds
        bite(client_uuid: other_uuid, fish_id: gill.id)

        undo

        expect_answer('removed')
        expect(user.catches.pluck(:client_uuid)).to eq([other_uuid])
        expect(tally.at_css('.m3-bite-mode__summary').text).to eq('1 Bluegill this session')
      end

      it 'undo by uuid can be repeated' do
        bite
        newest = create(:catch, user: user, spot: spot, fish: gill, logged_via: 'bite_mode', client_uuid: other_uuid)

        3.times do
          undo
          expect_answer('removed')
        end
        undo(client_uuid: SecureRandom.uuid_v7.tap { |never_saved| @never_saved = never_saved })
        expect_answer('removed', named: @never_saved)
        expect(user.catches).to contain_exactly(newest)
      end

      it "undo by uuid never touches another angler's catch" do
        theirs = create(:catch, user: create(:user), logged_via: 'bite_mode', client_uuid: uuid)

        undo

        expect_answer('removed')
        expect(Catch.exists?(theirs.id)).to be(true)
      end

      it 'leaves a catch from the form alone' do
        form
        undo

        expect_answer('removed')
        expect(user.catches.sole.client_uuid).to eq(uuid)
      end

      it "works when the spot is no longer the angler's, without a tally" do
        bite

        undo(spot_id: create(:spot, :public, users: [create(:user)]).id)

        expect_answer('removed')
        expect(body).not_to have_key('tally_html')
        expect(user.catches.reload).to be_empty
      end

      it 'works while the angler is suspended' do
        bite
        suspend!(user)

        undo

        expect_answer('removed')
        expect(user.catches.reload).to be_empty
      end

      it 'refuses a missing uuid or another angler and removes nothing' do
        bite

        undo(client_uuid: nil)
        expect_refusal(:unprocessable_content, 'invalid', named: nil)
        undo(angler_id: user.id + 1)
        expect_refusal(:conflict, 'other_angler')
        expect(user.catches.count).to eq(1)
      end
    end
  end

  describe 'refusals' do
    # Sends the same bad request to both routes and proves neither logged it.
    def expect_both_refused(status, error, named: uuid, on_bite: {}, on_form: [{}, {}])
      before = Catch.count
      bite(**on_bite)
      expect_refusal(status, error, named: named)
      form(on_form.first, **on_form.last)
      expect_refusal(status, error, named: named)
      expect(Catch.count).to eq(before)
    end

    it "signed out is a 401 with Devise's own body" do
      with_forgery_protection do
        [-> { bite }, -> { form }, -> { undo }].each do |request|
          expect { request.call }.not_to change(Catch, :count)
          expect(response).to have_http_status(:unauthorized)
          expect(body).to eq('error' => I18n.t('devise.failure.unauthenticated'))
        end
      end
      bite
      expect(response).to have_http_status(:unauthorized)
    end

    it 'a stale token is stale_token and leaves the angler signed in' do
      with_forgery_protection do
        sign_in user

        expect_both_refused(:unprocessable_content, 'stale_token',
                            on_bite: { authenticity_token: 'stale' }, on_form: [{ authenticity_token: 'stale' }, {}])

        get new_catch_path
        expect(response).to have_http_status(:ok)
        token = response.body[/<meta name="csrf-token" content="([^"]+)"/, 1]
        bite(headers: json.merge('X-CSRF-Token' => token))
        expect_answer('saved')
      end
    end

    it 'a stale token on a page form still goes to sign in' do
      with_forgery_protection do
        sign_in user

        expect { form(headers: turbo) }.not_to change(Catch, :count)
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    it 'another angler signed in, or no angler_id, is other_angler' do
      sign_in user

      [user.id + 1, nil, "#{user.id}x"].each do |angler_id|
        expect_both_refused(:conflict, 'other_angler', on_bite: { angler_id: angler_id },
                                                       on_form: [{ angler_id: angler_id }, {}])
      end
    end

    it 'other_angler comes before already_saved, so a uuid confirms nothing to the wrong angler' do
      sign_in user
      bite

      expect_both_refused(:conflict, 'other_angler', on_bite: { angler_id: 0 }, on_form: [{ angler_id: 0 }, {}])
    end

    it 'a suspended poster is suspended' do
      suspend!(user)
      sign_in user

      expect_both_refused(:forbidden, 'suspended', on_bite: { spot_id: 0 }, on_form: [{}, { spot_id: 0 }])
    end

    it 'a suspended poster using a page form is told on the page, as before' do
      suspend!(user)
      sign_in user

      expect { [bite(headers: turbo), form(headers: turbo)] }.not_to change(Catch, :count)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('Your account is under review')
    end

    it "a spot not one of the angler's is spot_gone" do
      sign_in user
      stranger = create(:user)

      [create(:spot, users: [stranger]).id, create(:spot, :public, users: [stranger]).id, 0].each do |spot_id|
        expect_both_refused(:not_found, 'spot_gone', on_bite: { spot_id: spot_id, fish_id: 0 },
                                                     on_form: [{}, { spot_id: spot_id, fish_id: 0 }])
      end
      bite(spot_id: nil)
      expect_refusal(:not_found, 'spot_gone')
    end

    it 'a form catch without a spot is not spot_gone' do
      sign_in user

      form(spot_id: '')

      expect_answer('saved')
      expect(user.catches.sole.spot).to be_nil
    end

    it 'a species that does not exist is species_gone' do
      sign_in user

      expect_both_refused(:not_found, 'species_gone', on_bite: { fish_id: 0, caught_at: 'nonsense' },
                                                      on_form: [{ late: '1' }, { fish_id: 0, caught_at: 'nonsense' }])
    end

    it 'invalid fields are invalid, with the messages' do
      sign_in user

      expect { form(weight: '-1') }.not_to change(Catch, :count)
      expect_refusal(:unprocessable_content, 'invalid')
      expect(body['messages']).to eq(['Weight must be greater than 0'])
      form(fish_id: '')
      expect_refusal(:unprocessable_content, 'invalid')
      expect(body['messages']).to eq(['Fish must exist'])
      form({ late: '1' }, caught_at: '')
      expect_refusal(:unprocessable_content, 'invalid')
      expect(body['messages']).to eq(["Caught at can't be blank"])
      expect(user.catches.reload).to be_empty
    end

    it 'an unreadable time is invalid' do
      sign_in user

      expect_both_refused(:unprocessable_content, 'invalid', on_bite: { caught_at: 'yesterday' },
                                                             on_form: [{ late: '1' }, { caught_at: 'yesterday' }])
      expect(body['messages']).to eq(['Caught at is not a time we can read'])
    end

    it 'a missing or malformed uuid is invalid' do
      sign_in user

      [nil, 'not-a-uuid', "#{uuid}0", [uuid]].each do |bad|
        expect_both_refused(:unprocessable_content, 'invalid', named: nil, on_bite: { client_uuid: bad },
                                                               on_form: [{ client_uuid: bad }, {}])
      end
      expect(body['messages']).to eq(['Client uuid is missing or not a UUID'])
    end

    it 'a form save with no catch fields is invalid' do
      sign_in user

      [nil, 'text', {}].each do |fields|
        # A JSON body: a form encoding cannot send an empty hash.
        expect do
          post catches_path, params: { client_uuid: uuid, angler_id: user.id, catch: fields }, as: :json
        end.not_to change(Catch, :count)
        expect_refusal(:unprocessable_content, 'invalid')
        expect(body['messages']).to eq(['Catch is missing'])
      end
    end

    it 'terms not agreed is a redirect with no uuid in it' do
      create(:catch, user: user, client_uuid: uuid)
      user.update_column(:agreed_to_terms, false)

      [-> { bite }, -> { form }, -> { undo }].each do |request|
        sign_in user
        expect { request.call }.not_to change(Catch, :count)
        expect(response).to redirect_to('/')
        expect(response.body).not_to include(uuid)
        expect(response.headers.to_h.values.join).not_to include(uuid)
      end
    end
  end
end
