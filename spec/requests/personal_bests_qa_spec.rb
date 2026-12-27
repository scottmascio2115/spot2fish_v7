# frozen_string_literal: true

require 'rails_helper'

# S2F-150 QA: independent checks of the personal best chip and notice, beyond
# the developer's examples in spec/requests/catches_spec.rb.
RSpec.describe 'Personal bests (QA)', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:other) { create(:user) }
  let(:crappie) { create(:fish, name: 'Black Crappie') }
  let(:perch) { create(:fish, name: 'Yellow Perch') }
  let(:turbo_stream) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:native_ua) { { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' } }

  around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

  # attrs may name owner:, fish: or any catch attribute.
  def log(length: nil, at: 1.day.ago, **attrs)
    attrs = { owner: user, fish: crappie, weight: nil }.merge(attrs)
    create(:catch, user: attrs.delete(:owner), spot: nil, length: length, caught_at: at, **attrs)
  end

  def catch_form(length: nil, weight: nil, fish: crappie, at: 1.hour.ago)
    { catch: { fish_id: fish.id, length: length.to_s, weight: weight.to_s, caught_at: at.strftime('%Y-%m-%dT%H:%M') } }
  end

  def page = Nokogiri::HTML(response.parsed_body.to_s)

  def chip_frame_ids
    page.css('[aria-label^="Personal best"]').map { |chip| chip.ancestors('turbo-frame').first['id'] }
  end

  def stream_replacements = page.css('turbo-stream[action="replace"]').pluck('target')

  it 'signed out: POST /catches redirects to sign in and saves nothing' do
    expect { post catches_path, params: catch_form(length: 15) }.not_to change(Catch, :count)
    expect(response).to redirect_to(new_user_session_path)
  end

  context 'when signed in' do
    before { sign_in user }

    it 'the app (Turbo Native) redirect flash carries the new personal best line' do
      log(length: 12, at: Time.zone.local(2026, 2, 3))

      post catches_path, params: catch_form(length: 15.5), headers: native_ua

      # The app gets a refresh_historical_location redirect with the notice as a param.
      notice = Rack::Utils.parse_query(URI(response.location).query)['notice']
      expect(notice)
        .to eq('Catch was successfully logged. New personal best Black Crappie: 15.5 in (was 12 in, February 2026).')
    end

    it "PATCH of another angler's catch is refused and leaks no personal best line" do
      theirs = log(length: 10, owner: other)
      log(length: 12, owner: other)

      patch catch_path(theirs), params: catch_form(length: 20)
      expect(flash[:alert]).to eq('Record not found')
      expect(flash[:notice]).to be_nil

      patch catch_path(theirs), params: catch_form(length: 20), headers: turbo_stream
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include('personal best')
      expect(theirs.reload.length).to eq(10)
    end

    it 'PATCH with a junk species id is ignored by the bookkeeping and never errors' do
      mine = log(length: 10)
      log(length: 12)

      patch catch_path(mine), params: { catch: { fish_id: 'abc; DROP', length: '20' } }

      expect(response.status).to be < 500
      expect(mine.reload.length).to eq(10)
    end

    it 'PATCH changing species announces the record in the new species and moves both chips' do
      old_crappie_pb = log(length: 14)
      crappie_runner_up = log(length: 11)
      log(length: 7)
      perch_pb = log(length: 8, fish: perch, at: Time.zone.local(2026, 6, 1))
      log(length: 6, fish: perch)

      patch catch_path(old_crappie_pb), params: { catch: { fish_id: perch.id } }, headers: turbo_stream

      expect(response.body).to include('New personal best Yellow Perch: 14 in (was 8 in, June 2026).')
      expect(stream_replacements).to contain_exactly("catch_#{old_crappie_pb.id}", "catch_#{crappie_runner_up.id}",
                                                     "catch_#{perch_pb.id}")
      expect(chip_frame_ids).to contain_exactly("catch_#{old_crappie_pb.id}", "catch_#{crappie_runner_up.id}")
    end

    it 'PATCH changing species leaves a lone remaining measured catch without a chip (two-catch rule)' do
      moved = log(length: 14)
      lone = log(length: 11)
      log(length: 6, fish: perch)

      patch catch_path(moved), params: { catch: { fish_id: perch.id } }, headers: turbo_stream

      expect(response.body).to include('New personal best Yellow Perch: 14 in')
      expect(stream_replacements).to eq(["catch_#{moved.id}"])
      expect(chip_frame_ids).to eq(["catch_#{moved.id}"])
      expect(PersonalBests.new(user).pb_for(crappie.id)).to be_nil
      expect(PersonalBests.new(user).best_for(crappie.id)).to eq(lone)
    end

    it 'a private, under-review previous best still counts for the notice' do
      hidden = log(length: 16, public: false, at: Time.zone.local(2026, 4, 9))
      create(:report, reportable: hidden, user: other)
      expect(hidden.reload).to be_under_review
      log(length: 9)

      post catches_path, params: catch_form(length: 15)
      expect(flash[:notice]).to eq('Catch was successfully logged.')

      post catches_path, params: catch_form(length: 17)
      expect(flash[:notice]).to end_with('New personal best Black Crappie: 17 in (was 16 in, April 2026).')
    end

    it 'a backdated catch beating the record still announces (it is the winner by length)' do
      log(length: 12, at: 2.days.ago)

      post catches_path, params: catch_form(length: 13, at: 1.year.ago)

      expect(flash[:notice]).to end_with('New personal best Black Crappie: 13 in (was 12 in, December 2026).')
    end

    it 'DELETE of the PB when only one measured catch is left gives nobody the chip' do
      survivor = log(length: 10)
      pb = log(length: 12)

      delete catch_path(pb), headers: turbo_stream

      expect(stream_replacements).to be_empty
      expect(chip_frame_ids).to be_empty
      get catches_path
      expect(response.body).to include("catch_#{survivor.id}")
      expect(chip_frame_ids).to be_empty
      expect(response.body).not_to include('personal best')
    end

    it 'the logbook marks a PB that sits on page 2 there and nowhere on page 1' do
      pb = log(length: 30, at: 1.year.ago)
      log(length: 5, at: 1.year.ago - 1.day)
      20.times { |i| log(length: 10 + (i % 5), at: i.hours.ago) }

      get catches_path
      expect(chip_frame_ids).to be_empty

      get catches_path(page: 2)
      expect(chip_frame_ids).to eq(["catch_#{pb.id}"])
    end

    # Edited in place by S2F-152: the profile timeline now shows the chip to
    # the owner too (was "shows no chip and runs no ranking query").
    it "the owner's own profile timeline shows the chip on their public PB in one ranking query" do
      log(length: 10, public: true)
      pb = log(length: 20, public: true)

      queries = sql_queries { get profile_path(user, type: 'catches') }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Black Crappie')
      expect(chip_frame_ids).to eq(["catch_#{pb.id}"])
      expect(queries.grep(/ROW_NUMBER/).size).to eq(1)
    end

    it 'the PB catch page renders the chip once with the accessible name' do
      log(length: 10)
      pb = log(length: 20)

      get catch_path(pb)

      expect(page.css('[aria-label="Personal best Black Crappie"]').size).to eq(1)
      expect(page.at_css('[aria-label="Personal best Black Crappie"]').text).to include('PB')
    end

    # S2F-154 (I-121): the two outcomes the anglers' reviewer held pct:25 on.
    describe 'mixed measures (S2F-154)' do
      let(:bass) { create(:fish, name: 'Largemouth Bass') }

      it 'same length and heavier: the notice names length and weight of both catches' do
        log(length: 18, fish: bass)
        old = log(length: 22, weight: 6, fish: bass, at: Time.zone.local(2026, 12, 2))

        post catches_path, params: catch_form(length: 22, weight: 7, fish: bass), headers: turbo_stream

        created = user.catches.order(:id).last
        expect(response.body)
          .to include('New personal best Largemouth Bass: 22 in, 7 lb (was 22 in, 6 lb, December 2026).')
        expect(stream_replacements).to eq(["catch_#{old.id}"])
        expect(chip_frame_ids).to eq(["catch_#{created.id}"])

        post catches_path, params: catch_form(length: 22, weight: 7, fish: bass)
        expect(flash[:notice]).to eq('Catch was successfully logged. Ties your personal best Largemouth Bass: 22 in.')
      end

      it 'a length-only catch after a weight-only best: no notice line, the chip stays on the weighed catch' do
        weighed = log(weight: 5)
        log(weight: 3)

        post catches_path, params: catch_form(length: 9), headers: turbo_stream

        expect(response.body).not_to include('personal best')
        expect(stream_replacements).to be_empty
        expect(chip_frame_ids).to be_empty

        post catches_path, params: catch_form(length: 99)
        expect(flash[:notice]).to eq('Catch was successfully logged.')

        get catches_path
        expect(chip_frame_ids).to eq(["catch_#{weighed.id}"])
      end

      it 'a length-only catch as the second measured catch gives the chip to the weight-only one' do
        weighed = log(weight: 5)

        post catches_path, params: catch_form(length: 9), headers: turbo_stream

        expect(response.body).not_to include('personal best')
        expect(stream_replacements).to eq(["catch_#{weighed.id}"])
        expect(chip_frame_ids).to eq(["catch_#{weighed.id}"])
      end
    end
  end

  # S2F-152 QA: the chip on other anglers' views (feed, profile, catch page),
  # beyond the developer's examples in feed/profiles/catches request specs.
  describe 'S2F-152: the chip for the crew' do
    let(:crew_viewer) { create(:user) }

    it 'signed out: GET /catches/:id of a public PB redirects to sign in and shows no chip' do
      log(length: 10, public: true)
      pb = log(length: 20, public: true)

      get catch_path(pb)

      expect(response).to redirect_to(new_user_session_path)
      expect(response.body).not_to include('Personal best')
    end

    it "a viewer the owner blocked cannot open the owner's public PB page" do
      log(length: 10, public: true)
      pb = log(length: 20, public: true)
      user.block(crew_viewer)
      sign_in crew_viewer

      get catch_path(pb)

      # HTML answers a hidden record with the app's "Record not found" redirect.
      expect(response).to have_http_status(:redirect)
      expect(flash[:alert]).to eq('Record not found')
      expect(response.body).not_to include('Personal best')
    end

    it "a stranger (no follow) sees the chip on another angler's public PB page" do
      log(length: 10, public: true)
      pb = log(length: 20, public: true)
      sign_in crew_viewer

      get catch_path(pb)

      expect(chip_frame_ids).to eq(["catch_#{pb.id}"])
    end

    it 'in the feed, the same public catch carries the chip for the crew but not for an owner ' \
       'whose private catch beats it' do
      log(length: 10, public: true)
      shown = log(length: 15, public: true)
      log(length: 22, public: false)
      crew_viewer.follow(user)

      sign_in crew_viewer
      get feed_path(type: 'catches')
      expect(chip_frame_ids).to eq(["catch_#{shown.id}"])
      expect(response.body).not_to include('22.0 in')

      sign_in user
      get feed_path(type: 'catches')
      expect(response.body).to include("catch_#{shown.id}")
      expect(chip_frame_ids).to be_empty
    end

    it "a crew member's reported bigger catch is hidden from the feed and the chip sits on the next public best" do
      log(length: 10, public: true)
      next_best = log(length: 15, public: true)
      reported = log(length: 25, public: true)
      create(:report, reportable: reported, user: other)
      crew_viewer.follow(user)
      sign_in crew_viewer

      get feed_path(type: 'catches')

      expect(response.body).not_to include("catch_#{reported.id}")
      expect(chip_frame_ids).to eq(["catch_#{next_best.id}"])
    end

    it 'unpublishing the public PB moves the chip for others to the next public best (Judge line)' do
      log(length: 10, public: true)
      runner_up = log(length: 15, public: true)
      pb = log(length: 20, public: true)
      pb.update!(public: false)
      sign_in crew_viewer

      get profile_path(user, type: 'catches')

      expect(chip_frame_ids).to eq(["catch_#{runner_up.id}"])
      expect(response.body).not_to include("catch_#{pb.id}")
    end

    it 'unmeasured public catches do not count toward the two-catch minimum for others' do
      shown = log(length: 15, public: true)
      log(public: true)
      sign_in crew_viewer

      get profile_path(user, type: 'catches')

      expect(response.body).to include("catch_#{shown.id}")
      expect(chip_frame_ids).to be_empty
    end

    it 'the app (Turbo Native) feed shows the chip on a crew PB' do
      log(length: 10, public: true)
      pb = log(length: 20, public: true)
      crew_viewer.follow(user)
      sign_in crew_viewer

      get feed_path(type: 'catches'), headers: native_ua

      expect(response).to have_http_status(:ok)
      expect(chip_frame_ids).to eq(["catch_#{pb.id}"])
    end

    it 'a later feed page (seed and anchor carried) marks a crew PB that sits there' do
      pb = log(length: 30, public: true, at: 1.year.ago)
      24.times { |i| log(length: 10 + (i % 5), public: true, at: i.hours.ago) }
      crew_viewer.follow(user)
      sign_in crew_viewer
      anchor = Time.current.to_i

      pages = [1, 2].map do |number|
        get feed_path(type: 'catches', page: number, seed: 7, at: anchor)
        expect(response).to have_http_status(:ok)
        [page.css('turbo-frame[id^="catch_"]').pluck('id'), chip_frame_ids]
      end

      on_page = pages.find { |ids, _| ids.include?("catch_#{pb.id}") }
      expect(on_page.last).to eq(["catch_#{pb.id}"])
      expect(pages.sum { |_, chips| chips.size }).to eq(1)
      expect(pages.flat_map(&:first).uniq.size).to eq(25)
    end

    # S2F-151 x S2F-152: the owner's "Your species" list and the crew's chip
    # coexist. The list ranks everything for the owner; the crew never gets the
    # list and ranks on public catches only.
    context 'with the owner\'s Your species list (S2F-151)' do
      let!(:public_small) { log(length: 10, public: true) }
      let!(:public_best) { log(length: 15, public: true) }
      let!(:private_best) { log(length: 22, public: false, notes: 'QA secret lunker') }

      before { crew_viewer.follow(user) }

      def species_best_links = page.css('details#your_species a').pluck('href')

      it 'the owner\'s list and logbook chip both point at the private best' do
        sign_in user

        get catches_path

        expect(species_best_links).to eq([catch_path(private_best)])
        expect(page.at_css('details#your_species').text).to include('22 in')
        expect(chip_frame_ids).to eq(["catch_#{private_best.id}"])
      end

      it 'the crew sees the chip on the public best and no species list or private best anywhere' do
        sign_in crew_viewer

        [feed_path, feed_path(type: 'catches'), profile_path(user), profile_path(user, type: 'catches'),
         catch_path(public_best)].each do |path|
          get path
          expect(response).to have_http_status(:ok), path
          expect(page.at_css('details#your_species')).to be_nil, path
          expect(chip_frame_ids).to eq(["catch_#{public_best.id}"]), path
          expect(response.body).not_to include("catch_#{private_best.id}", '22.0 in', '22 in', 'QA secret lunker')
        end
      end

      it 'the crew member\'s own logbook lists only their own species' do
        log(owner: crew_viewer, fish: perch, length: 8)
        sign_in crew_viewer

        get catches_path

        expect(page.css('details#your_species li').map { |row| row.text.squish }).to all(start_with('Yellow Perch'))
        expect(page.css('details#your_species li').size).to eq(1)
        expect(response.body).not_to include(catch_path(private_best), catch_path(public_best))
      end

      it 'following the owner\'s species link as the crew does not open the private best' do
        sign_in crew_viewer

        get catch_path(private_best)

        expect(response).to have_http_status(:redirect)
        expect(response.body).not_to include('Personal best', 'QA secret lunker')
      end
    end
  end
end

# S2F-151 QA: independent checks of the logbook's "Your species" list, beyond
# the developer's examples in spec/requests/catches_spec.rb and
# spec/services/personal_bests_spec.rb.
RSpec.describe 'Your species (QA)', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:crappie) { create(:fish, name: 'Black Crappie') }
  let(:native_ua) { { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' } }

  around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

  # attrs may name owner:, fish:, weight: or any catch attribute.
  def log(length: nil, at: 1.day.ago, **attrs)
    attrs = { owner: user, fish: crappie, weight: nil }.merge(attrs)
    create(:catch, user: attrs.delete(:owner), spot: nil, length: length, caught_at: at, **attrs)
  end

  def page = Nokogiri::HTML(response.parsed_body.to_s)

  def section = page.at_css('details#your_species')

  def rows = section.css('li.m3-species-summary__row')

  def summary_text
    summary = section.at_css('summary').dup
    summary.css('[aria-hidden="true"]').each(&:remove)
    summary.text.squish
  end

  it 'signed out: GET /catches redirects to sign in and renders no species list' do
    log(length: 10)

    get catches_path

    expect(response).to redirect_to(new_user_session_path)
    expect(response.body).not_to include('your_species')
  end

  context 'when signed in' do
    before { sign_in user }

    it "an own catch under review still counts, and can be the best: it is the owner's record" do
      reported = log(length: 30)
      log(length: 10)
      create(:report, reportable: reported, user: create(:user))
      expect(reported.reload).to be_under_review

      get catches_path

      expect(summary_text).to eq('Your species · 1')
      expect(rows.sole.text.squish).to include('2 catches', 'Best: 30 in')
      expect(rows.sole.at_css('a')['href']).to eq(catch_path(reported))
    end

    it "the best date matches the catch card's date for a catch just before midnight UTC" do
      best = log(length: 15, at: Time.utc(2026, 3, 4, 23, 59, 59))

      get catches_path

      card_date = page.at_css("turbo-frame#catch_#{best.id}").text.squish[/[A-Z][a-z]{2} \d{1,2}, \d{4}/]
      expect(card_date).to eq('Mar 4, 2026')
      expect(rows.sole.text.squish).to include("Best: 15 in · — · #{card_date}")
    end

    it 'GET /catches costs the same number of queries with 2 species or 12' do
      few = create_list(:fish, 2)
      many = create_list(:fish, 12)
      other_user = create(:user)
      # Both anglers have a full first page (20) plus more on later pages.
      24.times { |i| log(fish: few[i % 2], length: i + 1, at: (i + 1).hours.ago) }
      36.times { |i| log(owner: other_user, fish: many[i % 12], length: i + 1, weight: i + 1, at: (i + 1).hours.ago) }

      few_queries = count_queries { get catches_path }
      expect(rows.size).to eq(2)

      sign_in other_user
      many_queries = count_queries { get catches_path }
      expect(rows.size).to eq(12)
      expect(rows.map { |row| row.text.squish[/\d+ catch(es)?/] }.uniq).to eq(['3 catches'])

      expect(many_queries).to eq(few_queries)
    end

    it 'escapes a species name' do
      log(length: 10, fish: create(:fish, name: '<img src=x onerror=alert(1)>'))

      get catches_path

      expect(section.css('img')).to be_empty
      expect(response.body).not_to include('<img src=x')
    end

    it 'the Turbo Native app logbook shows the same list' do
      log(length: 12)
      log(fish: create(:fish, name: 'Walleye'))

      get catches_path, headers: native_ua

      expect(response).to have_http_status(:ok)
      expect(summary_text).to eq('Your species · 2')
    end

    it 'deleting the last catch of a species drops its row; deleting every catch drops the section' do
      walleye = create(:fish, name: 'Walleye')
      kept = log(length: 12)
      gone = log(fish: walleye)

      delete catch_path(gone)
      get catches_path
      expect(summary_text).to eq('Your species · 1')
      expect(response.body).not_to include('Walleye')

      delete catch_path(kept)
      get catches_path
      expect(section).to be_nil
      expect(response.body).to include('No catches logged yet')
    end

    it 'a frame request for another frame also skips the summary query' do
      log(length: 12)

      queries = sql_queries { get catches_path, headers: { 'Turbo-Frame' => 'new_catch' } }

      expect(response).to have_http_status(:ok)
      expect(queries.grep(/ROW_NUMBER/).grep(/fishes/)).to be_empty
    end

    describe 'with personal_bests at the admins stage' do
      before { stub_const('ENV', ENV.to_h.merge('FEATURE_PERSONAL_BESTS' => 'admins')) }

      it 'an angler sees the logbook as before, an admin sees the list' do
        log(length: 12)

        queries = sql_queries { get catches_path }
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Black Crappie')
        expect(section).to be_nil
        expect(queries.grep(/ROW_NUMBER/)).to be_empty

        admin = create(:user, :admin)
        log(owner: admin, length: 20)
        sign_in admin
        get catches_path
        expect(summary_text).to eq('Your species · 1')
      end
    end
  end
end
