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

  # A catch at the spot logged before this session started.
  def earlier_catch(caught_at:, bait_used:, fish: gill)
    create(:catch, user: user, spot: spot, fish: fish, caught_at: caught_at, created_at: caught_at,
                   bait_used: bait_used)
  end

  # The turbo streams of the last response, each as { action:, target:, node: }.
  def streams
    Nokogiri::HTML5.fragment(response.body).css('turbo-stream').map do |stream|
      { action: stream['action'], target: stream['target'], node: stream }
    end
  end

  # The one-line confirmations inside the replaced tally (S2F-042).
  def last_action_lines
    tallies = streams.select { |stream| stream[:target] == 'bite_tally' }
    tallies.flat_map { |stream| stream[:node].css('#bite_tally p.m3-bite-mode__last-action').map(&:text) }
           .map(&:strip)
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
        expect(page.at_css('#bite_tally button.m3-bite-mode__undo').to_h).to include('disabled')
        expect(page.css('.m3-bite-mode__last-action')).to be_empty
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

      it 'shows the bait that will be saved' do
        earlier_catch(caught_at: 2.hours.ago, bait_used: 'Chatterbait')

        get bite_catches_path(spot_id: spot.id)

        page = response.parsed_body
        expect(page.at_css('p#bite_bait.m3-bite-mode__bait').text.strip).to eq('Bait: Chatterbait')
        expect(page.css('.m3-bite-mode > *').map { |node| node['id'] || node['class'] }
                   .values_at(1, 2, 3)).to eq(%w[bite_tally bite_bait m3-bite-mode__species])
        expect(page.at_css('.m3-bite-mode__bait-change input[name=bait]')['value']).to eq('Chatterbait')
      end

      it 'shows Bait: none when there is no recent bait' do
        earlier_catch(caught_at: 45.days.ago, bait_used: 'Crankbait')

        get bite_catches_path(spot_id: spot.id)

        page = response.parsed_body
        expect(page.at_css('#bite_bait').text.strip).to eq('Bait: none')
        expect(response.body).not_to include('Crankbait')
        expect(page.at_css('.m3-bite-mode__bait-change input[name=bait]')['value']).to be_blank
      end

      it 'escapes the bait on the bite screen' do
        get bite_catches_path(spot_id: spot.id, bait: '<script>alert(1)</script>')

        expect(response.body).not_to include('<script>alert(1)</script>')
        expect(response.body).to include('Bait: &lt;script&gt;alert(1)&lt;/script&gt;')
      end

      it 'offers a Change bait form that reloads this page for the same session' do
        get bite_catches_path(spot_id: spot.id, since: (start - 5.minutes).to_i)

        change = response.parsed_body.at_css('details.m3-bite-mode__bait-change')
        expect(change.at_css('summary.m3-btn.m3-btn--text').text.strip).to eq('Change bait')
        form = change.at_css('form')
        expect(form['method']).to eq('get')
        expect(form['action']).to eq(bite_catches_path)
        expect(form.at_css('input[type=hidden][name=spot_id]')['value']).to eq(spot.id.to_s)
        expect(form.at_css('input[type=hidden][name=since]')['value']).to eq((start - 5.minutes).to_i.to_s)
        field = form.at_css('input[type=text][name=bait]')
        expect(field.to_h).to include('maxlength' => '100', 'autocomplete' => 'off')
        expect(form.at_css("label[for='#{field['id']}']").text.strip).to eq('Bait / lure')
        expect(form.at_css('.m3-btn.m3-btn--tonal').text.strip).to eq('Use this bait')
      end

      it "draws the bait field with the app's M3 input style, not the browser's bevel" do
        get bite_catches_path(spot_id: spot.id, since: (start - 5.minutes).to_i)

        field = response.parsed_body.at_css('details.m3-bite-mode__bait-change input#bite_mode_bait')
        expect(field['class'].split).to include('m3-input', 'm3-bite-mode__input')
      end

      it 'GET with a bait shows it and carries it on every bite form' do
        earlier_catch(caught_at: 1.hour.ago, bait_used: 'Chatterbait')
        create(:catch, user: user, spot: spot, fish: bass, created_at: start)

        get bite_catches_path(spot_id: spot.id, since: start.to_i, bait: '  Spinnerbait  ')

        page = response.parsed_body
        expect(page.at_css('#bite_bait').text.strip).to eq('Bait: Spinnerbait')
        expect(page.at_css('#bite_tally').text).to include('1 Largemouth Bass this session')
        forms = page.css('.m3-bite-mode__species form, form.m3-bite-mode__other-form, #bite_tally form')
        expect(forms.size).to eq(page.css('.m3-bite-mode__species button').size + 2)
        forms.each do |form|
          expect(form.css('input[type=hidden][name=bait]').map { |input| input['value'] }).to eq(['Spinnerbait'])
        end
      end

      it 'carries an empty bait on every bite form when there is none' do
        create(:catch, user: user, spot: spot, fish: bass, created_at: start, bait_used: nil)

        get bite_catches_path(spot_id: spot.id, since: start.to_i)

        forms = response.parsed_body.css('.m3-bite-mode__species form, form.m3-bite-mode__other-form, #bite_tally form')
        expect(forms.size).to be >= 3
        forms.each { |form| expect(form.at_css('input[type=hidden][name=bait]')['value'].to_s).to eq('') }
      end

      it 'reads the default bait once per page' do
        earlier_catch(caught_at: 1.hour.ago, bait_used: 'Chatterbait')
        allow(BiteModeSession).to receive(:new).and_wrap_original do |original, *args|
          original.call(*args).tap { |session| allow(session).to receive(:last_bait).and_call_original }
        end

        get bite_catches_path(spot_id: spot.id)

        expect(response.parsed_body.at_css('#bite_bait').text.strip).to eq('Bait: Chatterbait')
        expect(controller.instance_variable_get(:@bite_session)).to have_received(:last_bait).once
      end

      it 'starts the session now when since is too old' do
        create(:catch, user: user, spot: spot, fish: bass, created_at: start - 1.minute)

        get bite_catches_path(spot_id: spot.id, since: (start - 25.hours).to_i)

        expect(response.body).to include('No fish yet this session')
      end
    end

    describe 'POST /catches/bite' do
      # S2F-041: the bait catch sat 2 days back (the stale-bait bug); it is now
      # inside the 12-hour window.
      it 'POST logs a private catch with now, the species and the last bait at the spot' do
        earlier_catch(caught_at: 5.hours.ago, bait_used: 'Crankbait')
        earlier_catch(caught_at: 1.hour.ago, bait_used: nil)

        expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.to change(Catch, :count).by(1)

        logged = user.catches.order(:created_at, :id).last
        expect(logged).to have_attributes(spot: spot, fish: bass, caught_at: Time.current, public: false,
                                          bait_used: 'Crankbait')
      end

      it 'a 45-day-old bait is not copied onto a bite-mode catch' do
        earlier_catch(caught_at: 45.days.ago, bait_used: 'Crankbait')

        post bite_catches_path, params: bite_params(bass), headers: turbo

        expect(user.catches.order(:id).last).to have_attributes(fish: bass, bait_used: nil)
      end

      it 'POST saves the bait the page sent' do
        earlier_catch(caught_at: 1.hour.ago, bait_used: 'Chatterbait')

        post bite_catches_path, params: bite_params(bass).merge(bait: ' Spinnerbait '), headers: turbo

        expect(user.catches.order(:id).last).to have_attributes(fish: bass, bait_used: 'Spinnerbait')
        # The replaced tally's Undo form keeps the bait (a turbo stream, so no parsed_body).
        expect(response.body.scan(/<input[^>]*name="bait"[^>]*>/).join).to include('value="Spinnerbait"')
      end

      it 'Other saves the bait the page sent' do
        rare = create(:fish, name: 'Rare Sturgeon')

        post bite_catches_path, params: bite_params(rare).merge(bait: 'Cut shad'), headers: turbo

        expect(user.catches.order(:id).last).to have_attributes(fish: rare, bait_used: 'Cut shad')
      end

      it 'a blank bait saves no bait even with a recent bait at the spot' do
        earlier_catch(caught_at: 1.hour.ago, bait_used: 'Chatterbait')

        post bite_catches_path, params: bite_params(bass).merge(bait: '   '), headers: turbo

        expect(user.catches.order(:id).last).to have_attributes(fish: bass, bait_used: nil)
      end

      it 'a bait over 100 characters is cut to 100' do
        post bite_catches_path, params: bite_params(bass).merge(bait: "#{'x' * 100}tail"), headers: turbo

        expect(user.catches.order(:id).last.bait_used).to eq('x' * 100)
      end

      it 'the HTML fallback redirect keeps the session and the bait' do
        post bite_catches_path, params: bite_params(bass).merge(bait: 'Spinnerbait')

        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i, bait: 'Spinnerbait'))

        travel 5.seconds
        delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i, bait: '' }

        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i, bait: ''))
      end

      it 'the native app redirect keeps the session and the bait' do
        native = turbo.merge('User-Agent' => native_ua)
        post bite_catches_path, params: bite_params(bass).merge(bait: 'Spinnerbait'), headers: native

        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i, bait: 'Spinnerbait'))
        follow_redirect!(headers: native)
        expect(response.parsed_body.at_css('#bite_bait').text.strip).to eq('Bait: Spinnerbait')

        travel 5.seconds
        post bite_catches_path, params: bite_params(gill).merge(bait: 'Spinnerbait'), headers: native
        expect(user.catches.order(:id).last).to have_attributes(fish: gill, bait_used: 'Spinnerbait')

        delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i, bait: 'Spinnerbait' },
                                       headers: native
        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i, bait: 'Spinnerbait'))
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
        # S2F-042: the confirmation is one line in the tally, never a snackbar.
        expect(streams.map { |stream| stream.values_at(:action, :target) }).to eq([%w[replace bite_tally]])
        expect(response.body).not_to include('target="flash"')
        expect(last_action_lines).to eq(['Logged Bluegill.'])
        expect(response.body).to include('Undo last')
      end

      it 'a second log replaces the confirmation line instead of adding one' do
        post bite_catches_path, params: bite_params(bass), headers: turbo
        expect(last_action_lines).to eq(['Logged Largemouth Bass.'])

        post bite_catches_path, params: bite_params(gill), headers: turbo

        expect(streams.map { |stream| stream.values_at(:action, :target) }).to eq([%w[replace bite_tally]])
        expect(last_action_lines).to eq(['Logged Bluegill.'])
        expect(response.body).not_to include('Logged Largemouth Bass.')
        expect(response.body).not_to include('target="flash"')
      end

      it 'redirects an HTML request back to bite mode without a snackbar' do
        post bite_catches_path, params: bite_params(bass)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i))
        expect(flash[:notice]).to be_nil
        follow_redirect!
        expect(response.parsed_body.css('.m3-snackbar')).to be_empty
        expect(response.parsed_body.at_css('#bite_tally').text).to include('1 Largemouth Bass this session')
      end

      it 'redirects the iOS app back to bite mode without a snackbar' do
        native = turbo.merge('User-Agent' => native_ua)
        post bite_catches_path, params: bite_params(bass), headers: native

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i))
        expect(flash[:notice]).to be_nil
        follow_redirect!(headers: native)
        expect(response.parsed_body.css('.m3-snackbar')).to be_empty
        expect(response.parsed_body.at_css('#bite_tally').text).to include('1 Largemouth Bass this session')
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
        expect(last_action_lines).to be_empty

        travel 2.seconds
        expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.to change(Catch, :count).by(1)
      end

      it 'ignores a client_uuid the page sends: the double-tap rule still holds and nothing is named' do
        uuids = %w[0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11 5d3c1f9a-2b7e-4e0b-8a44-c1d2e3f4a5b6]

        expect do
          uuids.each do |uuid|
            post bite_catches_path, params: bite_params(bass).merge(client_uuid: uuid, angler_id: user.id),
                                    headers: turbo
          end
        end.to change(user.catches, :count).by(1)

        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(user.catches.sole).to have_attributes(client_uuid: nil, sent_late: false, caught_at: start)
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

      # S2F-042: only success moved into the tally; an error still interrupts.
      it 'a turbo-stream 404 still shows the Record not found alert snackbar' do
        post bite_catches_path, params: { spot_id: spot.id, since: start.to_i, fish_id: 0 }, headers: turbo

        expect(response).to have_http_status(:not_found)
        expect(streams.map { |stream| stream.values_at(:action, :target) }).to eq([%w[prepend flash]])
        expect(response.body).to include('Record not found')
        expect(response.body).to include('role="alert"')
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
        expect(streams.map { |stream| stream.values_at(:action, :target) }).to eq([%w[replace bite_tally]])
        expect(response.body).not_to include('target="flash"')
        expect(last_action_lines).to eq(['Removed the last catch.'])
      end

      it 'undo with an empty session deletes nothing' do
        create(:catch, user: user, spot: spot, fish: bass, created_at: start - 1.minute)

        expect do
          delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i }, headers: turbo
        end.not_to change(Catch, :count)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('No fish yet this session')
        expect(response.body).not_to include('Removed the last catch.')
        expect(response.body).not_to include('target="flash"')
        expect(last_action_lines).to be_empty
        expect(response.body).not_to include('m3-bite-mode__last-action')
      end

      it 'redirects an HTML request back to bite mode without a snackbar' do
        create(:catch, user: user, spot: spot, fish: bass, created_at: start)

        delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i }

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i))
        expect(flash[:notice]).to be_nil
        follow_redirect!
        expect(response.parsed_body.css('.m3-snackbar')).to be_empty
        expect(response.parsed_body.at_css('#bite_tally').text).to include('No fish yet this session')
      end

      it 'redirects the iOS app back to bite mode without a snackbar after undo' do
        create(:catch, user: user, spot: spot, fish: bass, created_at: start)
        native = turbo.merge('User-Agent' => native_ua)

        delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i }, headers: native

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(bite_catches_path(spot_id: spot.id, since: start.to_i))
        expect(flash[:notice]).to be_nil
      end
    end

    # S2F-205: a fish the angler undid stays undone when the phone sends it
    # again. Every rule is in catch_client_uuid_spec.rb.
    describe 'a catch named by the phone (JSON) and undone' do
      let(:named) { { client_uuid: '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11', angler_id: user.id } }

      def send_catch
        post bite_catches_path, params: bite_params(bass).merge(named, caught_at: start.iso8601), as: :json
      end

      def send_undo
        delete bite_last_catches_path, params: named.merge(spot_id: spot.id, since: start.to_i), as: :json
      end

      def tally = Nokogiri::HTML5.fragment(response.parsed_body['tally_html'])

      def tally_line = tally.at_css('.m3-bite-mode__last-action')&.text

      def expect_answer(result, last_action: nil)
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to include('client_uuid' => named[:client_uuid], 'result' => result)
        expect(tally_line).to eq(last_action)
      end

      it 'an undo that arrives before its create stops the late create' do
        send_undo
        expect_answer('removed')

        expect { send_catch }.not_to change(Catch, :count).from(0)
        expect_answer('already_saved')
        expect(tally.text).to include('No fish yet this session')
      end

      it 'a resend after the undo logs nothing and has no Logged line' do
        send_catch
        expect_answer('saved', last_action: 'Logged Largemouth Bass.')
        expect(user.catches.sole.client_uuid).to eq(named[:client_uuid])
        send_undo
        expect_answer('removed', last_action: 'Removed the last catch.')

        expect { send_catch }.not_to change(Catch, :count).from(0)
        expect_answer('already_saved')
        expect(tally.text).to include('No fish yet this session')
      end
    end
  end

  # S2F-084: the first fish logged at a spot from the "Want to try" list
  # takes the spot off the list and says so on the last-action line.
  describe 'want to try' do
    let(:spot) { create(:spot, users: [user], name: 'Dawn Cove', lat: 27.123456, long: -82.654321, want_to_try: true) }

    before { sign_in user }

    it 'the first bite-mode catch at a marked spot clears it and says so' do
      post bite_catches_path, params: bite_params(bass), headers: turbo

      expect(user.catches.sole.spot).to eq(spot)
      expect(spot.reload.want_to_try).to be(false)
      expect(last_action_lines).to eq(['Logged Largemouth Bass. First catch at a spot from your list!'])

      travel 5.seconds
      post bite_catches_path, params: bite_params(gill), headers: turbo
      expect(last_action_lines).to eq(['Logged Bluegill.'])
    end

    it 'undo does not re-mark the spot' do
      post bite_catches_path, params: bite_params(bass), headers: turbo
      travel 5.seconds

      delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i }, headers: turbo

      expect(user.catches.count).to eq(0)
      expect(last_action_lines).to eq(['Removed the last catch.'])
      expect(spot.reload.want_to_try).to be(false)
    end

    it 'flag off: bite mode leaves the mark' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:want_to_try_spots, anything).and_return(false)

      post bite_catches_path, params: bite_params(bass), headers: turbo

      expect(user.catches.sole.spot).to eq(spot)
      expect(spot.reload.want_to_try).to be(true)
      expect(last_action_lines).to eq(['Logged Largemouth Bass.'])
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

    it 'a client_uuid does not open bite mode to a page when bite_mode is off' do
      flag_off!
      sign_in user
      logged = create(:catch, user: user, spot: spot, fish: bass, created_at: start, logged_via: 'bite_mode',
                              client_uuid: '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11')
      named = { client_uuid: '5d3c1f9a-2b7e-4e0b-8a44-c1d2e3f4a5b6', angler_id: user.id }

      [{}, turbo].each do |headers|
        expect { post bite_catches_path, params: bite_params(bass).merge(named), headers: headers }
          .not_to change(Catch, :count)
        expect(response).to have_http_status(:not_found)

        delete bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i, angler_id: user.id,
                                                 client_uuid: logged.client_uuid }, headers: headers
        expect(response).to have_http_status(:not_found)
        expect(user.catches).to contain_exactly(logged)
      end
    end
  end
end
