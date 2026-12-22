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
  end
end
