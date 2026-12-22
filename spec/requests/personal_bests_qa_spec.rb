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

    it "the owner's own profile timeline shows no chip and runs no ranking query" do
      log(length: 10, public: true)
      log(length: 20, public: true)

      queries = sql_queries { get profile_path(user, type: 'catches') }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Black Crappie')
      expect(response.body).not_to include('Personal best')
      expect(queries.grep(/ROW_NUMBER|NULLS LAST/)).to be_empty
    end

    it 'the PB catch page renders the chip once with the accessible name' do
      log(length: 10)
      pb = log(length: 20)

      get catch_path(pb)

      expect(page.css('[aria-label="Personal best Black Crappie"]').size).to eq(1)
      expect(page.at_css('[aria-label="Personal best Black Crappie"]').text).to include('PB')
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
