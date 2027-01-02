# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Spots', type: :request do
  let(:user) { create(:user) }

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get spots_path
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'redirects a guest away from quick-mark without creating a spot' do
      expect do
        post quick_spots_path, params: { lat: '26.7', long: '-82.2' }
      end.not_to change(Spot, :count)
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  context 'when signed in' do
    before { sign_in user }

    describe 'GET /spots' do
      it 'lists the current user spots' do
        create(:spot, users: [user], name: 'Secret Lake')
        create(:spot, users: [create(:user)], name: 'Someone Elses Spot')

        get spots_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Secret Lake')
        expect(response.body).not_to include('Someone Elses Spot')
      end

      # Runtime env (S2F-125, S2F-139): the web layout builds the Maps script
      # tag from ENV['GOOGLE_KEY'], else the :GOOGLE_KEY credential. A blank or
      # whitespace-only variable counts as unset.
      it 'puts GOOGLE_KEY (else the credential, also when blank) into the Maps script tag' do
        create(:spot, users: [user], name: 'Maps Key Lake')
        allow(ENV).to receive(:[]).and_call_original
        allow(Rails.application.credentials).to receive(:dig).and_call_original
        allow(Rails.application.credentials).to receive(:dig).with(:GOOGLE_KEY).and_return('test-credential-maps-key')
        maps_src = lambda do |value|
          allow(ENV).to receive(:[]).with('GOOGLE_KEY').and_return(value)
          get spots_path
          expect(response).to have_http_status(:ok)
          tags = response.parsed_body.css('script[src*="maps.googleapis.com"]')
          expect(tags.size).to eq(1)
          tags.first['src']
        end

        expect(maps_src.call('test-maps-key')).to include('key=test-maps-key&')
        expect(maps_src.call(nil)).to include('key=test-credential-maps-key&')
        expect(maps_src.call('')).to include('key=test-credential-maps-key&')
        expect(maps_src.call('  ')).to include('key=test-credential-maps-key&')
      end

      it 'filters by name and sorts via params' do
        create(:spot, users: [user], name: 'Bass Cove')
        create(:spot, users: [user], name: 'Trout Run')

        get spots_path, params: { q: 'bass', sort: 'oldest' }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Bass Cove')
        expect(response.body).not_to include('Trout Run')
      end

      it 'paginates at 100 per page' do
        create_list(:spot, 101, users: [user])

        get spots_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('page=2')
      end

      # "Want to try" filter (S2F-083), read per angler through WantToTry.
      describe '?filter=want_to_try' do
        before do
          create(:spot, users: [user], name: 'Marked Inlet', want_to_try: true)
          create(:spot, users: [user], name: 'Proven Jetty')
        end

        it 'narrows My Spots to the marked spots when the flag is on' do
          get spots_path, params: { filter: 'want_to_try' }

          expect(response).to have_http_status(:ok)
          expect(response.body).to include('Marked Inlet')
          expect(response.body).not_to include('Proven Jetty')
        end

        it 'leaves the default listing unchanged when the flag is off for this angler' do
          allow(FeatureFlag).to receive(:enabled?).and_call_original
          allow(FeatureFlag).to receive(:enabled?).with(:want_to_try_spots, user).and_return(false)

          get spots_path, params: { filter: 'want_to_try' }
          filtered_body = response.body
          get spots_path

          expect(response).to have_http_status(:ok)
          expect(filtered_body).to include('Marked Inlet', 'Proven Jetty')
          expect(response.body).to include('Marked Inlet', 'Proven Jetty')
          expect(filtered_body).not_to match(/want.to.try/i)
        end
      end

      describe 'Public Spots tab (?tab=public)' do
        let(:other) { create(:user) }

        it "shows other anglers' public spots, never private/shared/own ones" do
          create(:spot, :public, users: [other], name: 'Open Reef')
          create(:spot, users: [other], name: 'Their Private Hole')
          create(:spot, :shared, users: [other], name: 'Their Shared Cove')
          create(:spot, :public, users: [user], name: 'My Own Public Spot')

          get spots_path(tab: 'public')

          expect(response).to have_http_status(:ok)
          expect(response.body).to include('Open Reef')
          expect(response.body).not_to include('Their Private Hole')
          expect(response.body).not_to include('Their Shared Cove')
          expect(response.body).not_to include('My Own Public Spot')
        end

        it 'rounds coordinates on public spots you do not own (privacy invariant)' do
          create(:spot, :public, users: [other], name: 'Fuzzy Reef', lat: 26.71234, long: -82.29876)

          get spots_path(tab: 'public')

          expect(response.body).to include('26.71, -82.3')
          expect(response.body).not_to include('26.71234')
        end

        it 'hides smoke-test and under-review public spots' do
          smoke = create(:user, :smoke_test)
          create(:spot, :public, users: [smoke], name: 'Smoke Reef')
          reported = create(:spot, :public, users: [other], name: 'Reported Reef')
          create(:report, reportable: reported, user: user)

          get spots_path(tab: 'public')

          expect(response.body).not_to include('Smoke Reef')
          expect(response.body).not_to include('Reported Reef')
        end

        it 'links to the full public spots map, but only on the public tab' do
          get spots_path(tab: 'public')
          expect(response.body).to include(%(href="#{public_spots_map_path}"))

          get spots_path
          expect(response.body).not_to include(%(href="#{public_spots_map_path}"))
        end

        it 'keeps search on the public tab and still offers the New Spot button' do
          create(:spot, :public, users: [other], name: 'Public Bass Cove')
          create(:spot, :public, users: [other], name: 'Public Trout Run')

          get spots_path(tab: 'public', q: 'bass')

          expect(response.body).to include('Public Bass Cove')
          expect(response.body).not_to include('Public Trout Run')
          expect(response.body).to include(%(href="#{new_spot_path}"))
          expect(response.body).to match(/name="tab"[^>]*value="public"/)
        end

        it 'renders both tabs with the active one marked' do
          get spots_path(tab: 'public')

          expect(response.body).to include('My Spots')
          active_segment = %r{m3-segmented__segment--active[^>]*>[^<]*<[^>]*>[^<]*</span><span>Public Spots}m
          expect(response.body).to match(active_segment)
        end
      end
    end

    # S2F-062: show now records the owner's "What works here" marker. What each
    # viewer gets back, and that only an owner is ever marked, stays as before.
    describe 'GET /spots/:id' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 6, 16, 12, 0, 0) }
      let(:owner) { create(:user) }
      let(:exact) { '26.71234' }
      let(:rounded) { '26.71' }

      around { |example| travel_to(now) { example.run } }

      def make_spot(*traits, **attrs)
        create(:spot, *traits, users: [owner], name: 'Pelican Flats', lat: 26.71234, long: -82.23456,
                               city: 'Boca Grande', state: 'FL', **attrs)
      end

      def seen_at(angler) = angler.reload.spot_patterns_seen_at

      def coords = response.parsed_body.at_css('.m3-spot-card__coords')&.text.to_s

      it 'renders for the owner with exact coords and records them as shown' do
        spot = make_spot
        sign_in owner

        get spot_path(spot)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Pelican Flats')
        expect(coords).to include(exact)
        expect(seen_at(owner)).to eq(now)
      end

      it 'records a co-owner as shown too' do
        spot = make_spot
        spot.users << user

        get spot_path(spot)

        expect(response).to have_http_status(:ok)
        expect(seen_at(user)).to eq(now)
      end

      it 'renders a public spot to a non-owner with rounded coords and records nothing' do
        spot = make_spot(:public)

        get spot_path(spot)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Pelican Flats')
        expect(coords).to include(rounded)
        expect(response.body).not_to include(exact)
        expect(seen_at(user)).to be_nil
        expect(seen_at(owner)).to be_nil
      end

      it 'renders a shared spot to its shared viewer with exact coords and records nothing' do
        spot = make_spot(:shared)
        create(:spot_share, spot: spot, user: user)

        get spot_path(spot)

        expect(response).to have_http_status(:ok)
        expect(coords).to include(exact)
        expect(seen_at(user)).to be_nil
        expect(seen_at(owner)).to be_nil
      end

      it "answers another angler's private spot as not found and records nothing" do
        spot = make_spot

        get spot_path(spot)

        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
        expect(seen_at(user)).to be_nil
        expect(seen_at(owner)).to be_nil
      end

      it 'answers a public spot of an angler who blocked the viewer as not found and records nothing' do
        spot = make_spot(:public)
        Block.create!(blocker: owner, blocked: user)

        get spot_path(spot)

        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
        expect(seen_at(user)).to be_nil
      end

      it 'refreshes an owner marker older than an hour without bumping updated_at' do
        spot = make_spot
        sign_in owner
        get spots_path # Devise trackable stamps the sign-in (and updated_at) here, not on the spot page
        owner.update_columns(updated_at: 1.day.ago, spot_patterns_seen_at: 2.hours.ago)

        get spot_path(spot)

        expect(response).to have_http_status(:ok)
        expect(owner.reload.updated_at).to eq(1.day.ago)
        expect(owner.spot_patterns_seen_at).to eq(now)
      end

      it 'renders and records nothing for the owner with spot_patterns off' do
        spot = make_spot
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:spot_patterns, anything).and_return(false)
        sign_in owner

        get spot_path(spot)

        expect(response).to have_http_status(:ok)
        expect(coords).to include(exact)
        expect(seen_at(owner)).to be_nil
      end

      # "Light and moon" (S2F-221): kept per angler and spot, on user_spots.
      describe 'recording who was shown the Light and moon card' do
        def showings(spot) = UserSpot.where(spot: spot).pluck(:user_id, :light_times_seen_at)

        def card = response.parsed_body.at_css('#light_times')

        it 'records the owner who opened the page, not their co-owner' do
          spot = make_spot
          spot.users << user
          sign_in owner

          get spot_path(spot)

          expect(response).to have_http_status(:ok)
          expect(card).to be_present
          expect(showings(spot)).to contain_exactly([owner.id, now], [user.id, nil])
        end

        it 'records nobody when a non-owner is shown the card on a public spot' do
          spot = make_spot(:public)

          get spot_path(spot)

          expect(response).to have_http_status(:ok)
          expect(card).to be_present
          expect(response.body).not_to include(exact)
          expect(showings(spot)).to eq([[owner.id, nil]])
        end
      end
    end

    describe 'GET /spots/new' do
      it 'leaves the pin-catches checkboxes unchecked' do
        angler_catch = create(:catch, :spotless, user: user)

        get new_spot_path

        checkbox = response.body[/<md-checkbox[^>]*value="#{angler_catch.id}"[^>]*>/]
        expect(checkbox).to be_present
        expect(checkbox).not_to include('checked')
      end

      # Opened as its own page there is no spots list for the create stream to
      # add to: the form must leave its frame and ask for a full visit.
      it 'marks the form standalone when the page is opened directly' do
        get new_spot_path

        expect(response.body).to include('data-turbo-frame="_top"')
        expect(response.body).to match(/<input[^>]*name="standalone"[^>]*value="1"/)
      end

      it 'leaves the form in its frame when the spots index loads it' do
        get new_spot_path, headers: { 'Turbo-Frame' => 'new_spot' }

        expect(response.body).not_to include('data-turbo-frame="_top"')
        expect(response.body).not_to include('name="standalone"')
      end
    end

    describe 'GET /spots/:id/edit' do
      # S2F-210 (delete_confirm): the spot's Delete link asks first; with the flag off it is as before.
      describe 'the Delete spot link' do
        let(:spot) { create(:spot, users: [user], name: 'Doomed Pond') }
        let(:delete_link) { response.parsed_body.at_css(%(a[href="#{spot_path(spot)}"][data-turbo-method="delete"])) }

        it 'asks "Delete this spot?" before deleting with delete_confirm on' do
          get edit_spot_path(spot)

          expect(delete_link.text).to include('Delete Doomed Pond Fishing Spot')
          expect(delete_link['data-turbo-confirm']).to eq("Delete this spot? This can't be undone.")
        end

        it 'renders without a confirm, as before, with delete_confirm off' do
          allow(FeatureFlag).to receive(:enabled?).and_call_original
          allow(FeatureFlag).to receive(:enabled?).with(:delete_confirm, anything).and_return(false)

          get edit_spot_path(spot)

          expect(delete_link.text).to include('Delete Doomed Pond Fishing Spot')
          expect(delete_link.attributes.keys)
            .to contain_exactly('href', 'class', 'data-method', 'data-turbo-method', 'rel')
        end
      end

      it 'checks only the catches already pinned to the spot' do
        spot = create(:spot, users: [user])
        pinned = create(:catch, user: user, spot: spot)
        spotless = create(:catch, :spotless, user: user)

        get edit_spot_path(spot)

        # Only the catch boxes: the "want to try" box (S2F-083) also has value="1".
        catch_box = lambda do |id|
          response.body[/<md-checkbox(?=[^>]*name="spot\[catch_ids\]\[\]")[^>]*value="#{id}"[^>]*>/]
        end
        pinned_box = catch_box.call(pinned.id)
        spotless_box = catch_box.call(spotless.id)
        expect(pinned_box).not_to be_nil
        expect(spotless_box).not_to be_nil
        expect(pinned_box).to include('checked')
        expect(spotless_box).not_to include('checked')
      end

      it 'offers only catches without a spot or already at this one, newest first' do
        spot = create(:spot, users: [user])
        middle = create(:catch, user: user, spot: spot, caught_at: 3.days.ago)
        oldest = create(:catch, :spotless, user: user, caught_at: 5.days.ago)
        newest = create(:catch, :spotless, user: user, caught_at: 1.day.ago)
        create(:catch, user: user, caught_at: 2.days.ago) # at another of the angler's spots

        get edit_spot_path(spot)

        offered = response.parsed_body.css('md-checkbox[name="spot[catch_ids][]"]').pluck('value')
        expect(offered).to eq([newest, middle, oldest].map { |angler_catch| angler_catch.id.to_s })
      end
    end

    describe 'POST /spots' do
      let(:valid_params) do
        { spot: { name: 'New Spot', text: 'Great fishing', lat: '26.7', long: '-82.2' } }
      end

      it 'creates a spot and redirects to the index' do
        expect { post spots_path, params: valid_params }.to change(user.spots, :count).by(1)
        expect(response).to redirect_to(spots_path)
      end

      it 'surfaces the first-spot next-step nudge on the first spot' do
        post spots_path, params: valid_params, as: :turbo_stream
        expect(response.body).to include('First spot saved')
      end

      context 'from the standalone form (/spots/new opened directly)' do
        it 'sends the browser to the spots index, where the new spot and the notice are' do
          post spots_path, params: valid_params.merge(standalone: '1'), as: :turbo_stream

          expect(response).to redirect_to(spots_path)
          expect(response).to have_http_status(:see_other)
          follow_redirect!
          expect(response.body).to include('New Spot', 'Spot was successfully created.')
        end

        it 'still surfaces the first-spot nudge, after the redirect' do
          post spots_path, params: valid_params.merge(standalone: '1'), as: :turbo_stream
          follow_redirect!

          expect(response.body).to include('First spot saved')
        end

        it 'omits the nudge once the angler already has a spot' do
          create(:spot, users: [user])
          post spots_path, params: valid_params.merge(standalone: '1'), as: :turbo_stream
          follow_redirect!

          expect(response.body).to include('Spot was successfully created.')
          expect(response.body).not_to include('First spot saved')
        end

        it 'closes the form and reloads the list in the iOS app, which shows the form as a modal' do
          native_ua = 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone'

          post spots_path, params: valid_params.merge(standalone: '1'), headers: { 'User-Agent' => native_ua }

          expect(user.spots.count).to eq(1)
          expect(response.location).to include('refresh_historical_location')
        end

        it 're-renders the whole form page, still standalone, when the spot is invalid' do
          post spots_path, params: { spot: { name: '' }, standalone: '1' }

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.body).to include('data-turbo-frame="_top"')
        end
      end

      it 'omits the nudge once the angler already has a spot' do
        create(:spot, users: [user])
        post spots_path, params: valid_params, as: :turbo_stream
        expect(response.body).not_to include('First spot saved')
      end

      it 'rejects a spot without a name' do
        post spots_path, params: { spot: { name: '', lat: '26.7', long: '-82.2' } }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'renders inline field validation on the invalid field' do
        post spots_path, params: { spot: { name: '', lat: '26.7', long: '-82.2' } }

        # The blank name field carries the Material Web error state + aria-invalid...
        expect(response.body).to include('aria-invalid')
        # ...and the top block is now a concise pointer, not a message dump.
        expect(response.body).to include('Please fix the highlighted fields below.')
      end

      it 'pins selected spot-less catches to the new spot' do
        angler_catch = create(:catch, :spotless, user: user)

        post spots_path, params: valid_params.deep_merge(spot: { catch_ids: [angler_catch.id] })

        expect(angler_catch.reload.spot).to eq(user.spots.last)
      end

      it 'ignores catch_ids that belong to another angler' do
        others_catch = create(:catch, :spotless, user: create(:user))

        post spots_path, params: valid_params.deep_merge(spot: { catch_ids: [others_catch.id] })

        expect(others_catch.reload.spot).to be_nil
      end
    end

    describe 'Mark Spot FAB (every signed-in page, both platforms)' do
      let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

      it 'renders the FAB with the native bridge binding in the app variant' do
        get spots_path, headers: { 'User-Agent' => native_ua }

        expect(response.body).to include('bridge--geolocation#mark')
        expect(response.body).to include('Mark Spot')
        expect(response.body).to include("data-bridge--geolocation-quick-url-value=\"#{quick_spots_path}\"")
      end

      it 'renders the FAB with the browser-geolocation binding on the web' do
        get spots_path

        # Rails escapes the data-action value, so `->` renders as `-&gt;`.
        expect(response.body).to include('click-&gt;geolocation#mark')
        expect(response.body).to include('Mark Spot')
        expect(response.body).to include("data-geolocation-quick-url-value=\"#{quick_spots_path}\"")
      end

      it 'follows the angler beyond the Spots page (tour anchor included)' do
        get feed_path

        expect(response.body).to include('data-tour="mark-spot"')
      end

      it 'stays off form pages, where it would float over the save button' do
        get new_spot_path

        expect(response.body).not_to include('Mark Spot')
        expect(response.body).not_to include('has-mark-spot-fab')
      end

      # S2F-112: the body class reserves room under the page so its last line
      # scrolls clear of the button (the bite report ice disclaimer on phones).
      it 'marks the body so the end of the page clears the button, on the web and in the app' do
        get spots_path
        expect(response.body).to match(/<body[^>]*class="[^"]*\bhas-mark-spot-fab\b/)

        get spots_path, headers: { 'User-Agent' => native_ua }
        expect(response.body).to match(/<body[^>]*class="[^"]*\bhas-mark-spot-fab\b/)
      end

      it 'hides the FAB for a suspended poster even in the app' do
        3.times { create(:report, reportable: create(:post, user: user)) }

        get spots_path, headers: { 'User-Agent' => native_ua }

        expect(response.body).not_to include('bridge--geolocation#mark')
        expect(response.body).not_to include('has-mark-spot-fab')
      end

      # S2F-112 QA: the body class must travel with the button itself, page by
      # page and on both layouts, so no FAB page ends under it and no form page
      # gains the extra bottom room.
      describe 'the has-mark-spot-fab body class follows the button' do
        let(:body_class) { /<body[^>]*class="[^"]*\bhas-mark-spot-fab\b/ }
        let(:own_spot) { create(:spot, users: [user]) }
        let(:own_catch) { create(:catch, user: user) }

        def expect_class_with_fab(path, fab:, headers: {})
          body = page_body(path, headers)
          expect(body.include?('m3-fab--mark-spot')).to eq(fab), "FAB on #{path}"
          expect(body.match?(body_class)).to eq(fab), "body class on #{path}"
        end

        def page_body(path, headers)
          get path, headers: headers
          expect(response).to have_http_status(:ok), "GET #{path} was #{response.status}"
          response.body
        end

        it 'is on every list and detail page that shows the button, web and app' do
          [{}, { 'User-Agent' => native_ua }].each do |headers|
            [feed_path, spots_path, spot_path(own_spot), catches_path, trophies_path, profiles_path].each do |path|
              expect_class_with_fab(path, fab: true, headers: headers)
            end
          end
        end

        it 'is off the form pages and Skipper chat, web and app' do
          [{}, { 'User-Agent' => native_ua }].each do |headers|
            [new_spot_path, edit_spot_path(own_spot), new_catch_path, edit_catch_path(own_catch),
             edit_my_profile_path, ai_fishing_guide_path].each do |path|
              expect_class_with_fab(path, fab: false, headers: headers)
            end
          end
        end

        it 'is off for a suspended poster on the web too' do
          3.times { create(:report, reportable: create(:post, user: user)) }

          expect_class_with_fab(spots_path, fab: false)
        end

        it 'is off for a signed-out visitor on the public spots page' do
          sign_out user

          expect_class_with_fab(public_spots_path, fab: false)
          expect_class_with_fab(public_spots_path, fab: false, headers: { 'User-Agent' => native_ua })
        end
      end
    end

    describe 'POST /spots/quick' do
      it 'creates one private spot at the exact coordinates and redirects to its show page' do
        expect do
          post quick_spots_path, params: { lat: '26.71234', long: '-82.29876' }
        end.to change(user.spots, :count).by(1)

        spot = user.spots.last
        expect(spot.lat.to_f).to eq(26.71234)
        expect(spot.long.to_f).to eq(-82.29876)
        expect(spot.visibility).to eq('private_spot')
        expect(spot.name).to be_present
        expect(response).to redirect_to(spot_path(spot))
      end

      it 'surfaces an autofocused inline rename field on the landing page' do
        post quick_spots_path, params: { lat: '26.7', long: '-82.2' }
        follow_redirect!

        expect(response.body).to include('Spot marked!')
        expect(response.body).to include('autofocus')
      end

      it 'ignores any extra params beyond lat/long' do
        post quick_spots_path, params: { lat: '26.7', long: '-82.2', name: 'Hacked', visibility: 'public_spot' }

        spot = user.spots.last
        expect(spot.name).not_to eq('Hacked')
        expect(spot.visibility).to eq('private_spot')
      end

      it 'creates nothing and alerts when coordinates are missing' do
        expect do
          post quick_spots_path, params: { lat: '', long: '' }
        end.not_to change(Spot, :count)

        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to be_present
      end

      it 'says the location was not available when only one coordinate arrives' do
        [{ lat: '26.7' }, { long: '-82.2' }].each do |half_a_fix|
          expect { post quick_spots_path, params: half_a_fix }.not_to change(Spot, :count)

          expect(response).to redirect_to(spots_path)
          expect(flash[:alert]).to include("your location wasn't available")
        end
      end

      # Letters, digits and spaces only, so the card's titleize leaves it alone.
      it 'names the spot after the day and time it was marked, in a form the card can show' do
        post quick_spots_path, params: { lat: '26.7', long: '-82.2' }

        expect(user.spots.last.name).to match(/\AQuick Spot [A-Z][a-z]{2} \d{1,2} \d{1,2} \d{2} [AP]M\z/)
      end

      it 'creates nothing when coordinates are out of range' do
        expect do
          post quick_spots_path, params: { lat: '999', long: '-82.2' }
        end.not_to change(Spot, :count)

        expect(response).to redirect_to(spots_path)
      end

      it 'creates nothing when coordinates are unparseable' do
        expect do
          post quick_spots_path, params: { lat: 'abc', long: 'xyz' }
        end.not_to change(Spot, :count)

        expect(response).to redirect_to(spots_path)
      end

      it 'blocks a suspended poster' do
        3.times { create(:report, reportable: create(:post, user: user)) }

        expect do
          post quick_spots_path, params: { lat: '26.7', long: '-82.2' }
        end.not_to change(Spot, :count)
        expect(response).to redirect_to(feed_path)
      end

      context 'in the iOS app variant (Turbo Native UA)' do
        let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

        it 'redirects to the new spot show page for the shell to follow' do
          expect do
            post quick_spots_path, params: { lat: '26.7', long: '-82.2' }, headers: { 'User-Agent' => native_ua }
          end.to change(user.spots, :count).by(1)

          expect(response).to have_http_status(:found)
          expect(response).to redirect_to(spot_path(user.spots.last))
        end
      end
    end

    describe 'PATCH /spots/:id' do
      it 'updates the spot' do
        spot = create(:spot, users: [user], text: 'old')
        patch spot_path(spot), params: { spot: { text: 'updated notes' } }

        expect(response).to redirect_to(spots_path)
        expect(spot.reload.text).to eq('updated notes')
      end

      it 'saves want_to_try when the flag is on' do
        spot = create(:spot, users: [user])

        patch spot_path(spot), params: { spot: { want_to_try: '1' } }

        expect(response).to redirect_to(spots_path)
        expect(spot.reload.want_to_try).to be(true)
      end

      it 'ignores want_to_try when the flag is off for this angler, still saving the rest' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:want_to_try_spots, user).and_return(false)
        marked = create(:spot, users: [user], want_to_try: true)
        plain = create(:spot, users: [user], text: 'old')

        patch spot_path(plain), params: { spot: { text: 'new notes', want_to_try: '1' } }
        patch spot_path(marked), params: { spot: { want_to_try: '0' } }

        expect(response).to redirect_to(spots_path)
        expect(plain.reload).to have_attributes(text: 'new notes', want_to_try: false)
        expect(marked.reload.want_to_try).to be(true)
      end

      it 'pins a spot-less catch and detaches an unchecked one' do
        spot = create(:spot, users: [user])
        attaching = create(:catch, :spotless, user: user)
        detaching = create(:catch, user: user, spot: spot)

        patch spot_path(spot), params: { spot: { catch_ids: [attaching.id] } }

        expect(attaching.reload.spot).to eq(spot)
        expect(detaching.reload.spot).to be_nil
      end

      # The quick-rename field on the show page sends the name alone.
      it 'keeps the pinned catches when only the name is sent' do
        spot = create(:spot, users: [user])
        pinned = create(:catch, user: user, spot: spot)

        patch spot_path(spot), params: { spot: { name: 'North Jetty' } }

        expect(spot.reload.name).to eq('North Jetty')
        expect(pinned.reload.spot).to eq(spot)
      end

      it 'leaves a spot-less catch that was not ticked without a spot' do
        spot = create(:spot, users: [user])
        ticked = create(:catch, :spotless, user: user)
        not_ticked = create(:catch, :spotless, user: user)

        patch spot_path(spot), params: { spot: { catch_ids: ['', ticked.id] } }

        expect(ticked.reload.spot).to eq(spot)
        expect(not_ticked.reload.spot).to be_nil
      end

      it "never moves a catch away from another of the angler's spots" do
        spot = create(:spot, users: [user])
        elsewhere = create(:catch, user: user)

        expect { patch spot_path(spot), params: { spot: { catch_ids: [elsewhere.id] } } }
          .not_to(change { elsewhere.reload.spot_id })
      end

      it 'detaches every catch when what is sent names none of them' do
        spot = create(:spot, users: [user])

        [[''], ['', 'abc'], [false]].each do |nothing_ticked|
          pinned = create(:catch, user: user, spot: spot)

          patch spot_path(spot), params: { spot: { catch_ids: nothing_ticked } }.to_json,
                                 headers: { 'CONTENT_TYPE' => 'application/json' }

          expect(response).to redirect_to(spots_path)
          expect(pinned.reload.spot).to be_nil, "still pinned after #{nothing_ticked.inspect}"
        end
      end
    end

    describe 'DELETE /spots/:id' do
      it 'destroys the spot' do
        spot = create(:spot, users: [user])
        expect { delete spot_path(spot) }.to change(Spot, :count).by(-1)
      end
    end

    # Owner CRUD goes through set_spot (current_user.spots), unlike show's
    # viewability guard: another angler's spot, even a public one they can
    # view, answers as not found to edit, update and destroy.
    describe "another angler's public spot" do
      let!(:theirs) { create(:spot, :public, users: [create(:user)], name: 'Their Reef', text: 'kept') }

      it 'can be viewed but not edited, updated or destroyed' do
        get spot_path(theirs)
        expect(response).to have_http_status(:ok)

        get edit_spot_path(theirs)
        expect(flash[:alert]).to eq('Record not found')

        patch spot_path(theirs), params: { spot: { name: 'Mine Now', text: 'taken' } }
        expect(flash[:alert]).to eq('Record not found')
        expect(theirs.reload).to have_attributes(name: 'Their Reef', text: 'kept')

        expect { delete spot_path(theirs) }.not_to change(Spot, :count)
        expect(flash[:alert]).to eq('Record not found')
      end
    end

    describe 'moderation' do
      it 'blocks a suspended user from creating a spot' do
        3.times { create(:report, reportable: create(:post, user: user)) }

        expect do
          post spots_path, params: { spot: { name: 'Blocked Spot', lat: '26.7', long: '-82.2' } }
        end.not_to change(Spot, :count)
        expect(response).to redirect_to(feed_path)
        follow_redirect!
        expect(response.body).to include('under review')
      end

      it 'hides an under-review spot from a non-owner direct link' do
        spot = create(:spot, :public, users: [create(:user)], name: 'Flagged Reef')
        create(:report, reportable: spot)

        get spot_path(spot)

        expect(response).to redirect_to(spots_path)
        follow_redirect!
        expect(response.body).to include('under review')
      end

      it 'still lets an admin open an under-review spot to review it' do
        spot = create(:spot, :public, users: [create(:user)], name: 'Flagged Reef')
        create(:report, reportable: spot)
        sign_in create(:user, :admin)

        get spot_path(spot)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Flagged Reef')
      end

      it 'still lets the owner view their own under-review spot' do
        spot = create(:spot, :public, users: [user], name: 'My Flagged Reef')
        create(:report, reportable: spot)

        get spot_path(spot)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('My Flagged Reef')
      end
    end
  end
end
