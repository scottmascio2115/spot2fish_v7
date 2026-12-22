# frozen_string_literal: true

require 'rails_helper'

# "Recent bite reports" on a spot page (S2F-091): the crew's reports, from
# SpotReport.crew_recent, behind the spot_bite_reports flag. The rule itself
# (owners and the reporter's followers, 7 days, 3, not under review, no blocks,
# no smoke-test reporters) is S2F-089's and is unit-tested in
# spec/models/spot_report_spec.rb; this proves the page renders it and only it.
RSpec.describe 'Crew bite reports on a spot page', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:hint) { 'Bite reports from anglers you follow, and from anyone on a spot you own, in the last 7 days.' }
  let(:now) { Time.zone.local(2026, 12, 17, 15, 0, 0) }
  let(:owner) { create(:user, display_name: 'owner olive') }
  let(:reporter) { create(:user, display_name: 'reporter rita') }
  let(:follower) { create(:user, display_name: 'follower fred') }
  let(:stranger) { create(:user, display_name: 'stranger sam') }
  let(:spot) do
    create(:spot, :public, users: [owner], name: 'Openpier', lat: 45.123456, long: -93.654321,
                           city: 'Duluth', state: 'Minnesota')
  end

  around { |example| travel_to(now) { example.run } }

  before { follower.follow(reporter) }

  def report_by(user, at: now, **attrs)
    create(:spot_report, user:, spot:, created_at: at, **attrs)
  end

  def crew
    response.parsed_body.at_css('#crew_bite_reports')
  end

  def crew_rows
    response.parsed_body.css('#crew_bite_reports .m3-bite-report')
  end

  def view_spot_as(user)
    sign_in user
    get spot_path(spot)
    expect(response).to have_http_status(:ok)
  end

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:spot_bite_reports, anything).and_return(false)
  end

  describe 'who sees a report' do
    it "the owner sees a stranger's report on their public spot" do
      report_by(reporter, note: 'Crappies on minnows')

      view_spot_as(owner)

      expect(crew).to be_present
      expect(crew.at_css('.card-header').text.squish).to include('Recent bite reports')
      expect(crew.text.squish).to include(hint, 'Reporter Rita', 'Slow', 'today', 'Crappies on minnows')
    end

    it 'a co-owner sees it too' do
      co_owner = create(:user)
      spot.users << co_owner
      report_by(reporter)

      view_spot_as(co_owner)

      expect(crew_rows.size).to eq(1)
    end

    it 'a follower sees it' do
      report_by(reporter, bite: :hot, note: 'Walleye at dusk', at: 2.days.ago)

      view_spot_as(follower)

      row = crew_rows.sole
      expect(row.text.squish).to include('Reporter Rita', 'Hot', '2 days ago', 'Walleye at dusk')
      expect(row.text).not_to include('today')
      link = row.at_css("a[href='#{profile_path(reporter)}']")
      expect(link.element_children.last.text.squish).to eq('Reporter Rita') # after the avatar
      expect(link.at_css('.m3-avatar')).to be_present
    end

    it 'shows at most 3, newest first, with the ice line and disclaimer' do
      reporters = create_list(:user, 4).each_with_index.map do |user, index|
        report_by(user, note: "Note #{index}", at: (index + 1).days.ago,
                        ice_thickness_in: (index.zero? ? 6.5 : nil))
        user
      end

      view_spot_as(owner)

      expect(crew_rows.map { |row| row.at_css('.m3-bite-report__note').text }).to eq(['Note 0', 'Note 1', 'Note 2'])
      expect(crew_rows.first.at_css("a[href='#{profile_path(reporters.first)}']")).to be_present
      ice = crew_rows.first.css('.m3-bite-report__ice p').map { |line| line.text.squish }
      expect(ice).to eq(['Ice: 6.5 in (angler-reported, Dec 16)',
                         'Not a safety guarantee. Check ice conditions with your state agency before going out.'])
      expect(crew_rows.drop(1).map { |row| row.at_css('.m3-bite-report__ice') }).to all(be_nil)
      expect(crew.text).not_to match(/\b(safe|verified|confirmed)\b/i)
    end

    it 'a stranger on a public spot sees none' do
      report_by(reporter)

      view_spot_as(stranger)

      expect(crew).to be_nil
      expect(response.body).not_to include('Reporter Rita', 'Recent bite reports')
    end

    it 'a report older than 7 days is gone' do
      report_by(reporter, note: 'Old news', at: 7.days.ago - 1.minute)

      view_spot_as(owner)

      expect(crew).to be_nil
      expect(response.body).not_to include('Old news')
    end

    it 'a report under review is hidden' do
      report = report_by(reporter, note: 'Flagged note')
      create(:report, reportable: report, user: stranger)

      view_spot_as(owner)

      expect(crew).to be_nil
      expect(response.body).not_to include('Flagged note')
    end

    it "a smoke-test account's report never shows" do
      report_by(create(:user, smoke_test: true), note: 'Smoke note')

      view_spot_as(owner)

      expect(crew).to be_nil
      expect(response.body).not_to include('Smoke note')
    end

    it "the viewer's own reports are not repeated" do
      report_by(owner, note: 'My own note')

      view_spot_as(owner)

      expect(crew).to be_nil
      expect(response.parsed_body.at_css('#own_bite_reports').text).to include('My own note')
      expect(response.body.scan('My own note').size).to eq(1)
    end

    it 'no section with nothing to show' do
      view_spot_as(owner)

      expect(crew).to be_nil
      expect(response.body).not_to include('Recent bite reports', hint)
    end
  end

  describe 'what a report shows' do
    it 'escapes the note as plain text' do
      report_by(reporter, note: '<b>bold</b> <script>alert(1)</script>')

      view_spot_as(owner)

      note = crew_rows.sole.at_css('.m3-bite-report__note')
      expect(note.text).to eq('<b>bold</b> <script>alert(1)</script>')
      expect(note.css('b, script')).to be_empty
    end

    it 'shows no coordinates, map, address or link but the profile and the report form' do
      report_by(reporter, ice_thickness_in: 4)

      view_spot_as(follower)

      html = crew.to_html
      expect(html).not_to include('45.12', '93.65', 'Duluth', 'Minnesota', 'Openpier', spot.address)
      expect(crew.css('[data-controller*="map"], .leaflet-container, [data-lat], [data-lng]')).to be_empty
      expect(crew.css('a').pluck('href').uniq).to eq([profile_path(reporter)])
      expect(crew.css('form').pluck('action').uniq).to eq([reports_path])
    end
  end

  describe 'reporting a crew report' do
    it 'has the usual Report button' do
      report = report_by(reporter)

      view_spot_as(follower)

      row = crew_rows.sole
      expect(row['id']).to eq("spot_report_#{report.id}")
      expect(row.at_css('summary.m3-report-btn')).to be_present
      expect(row.at_css('input[name="reportable_type"]')['value']).to eq('SpotReport')
      expect(row.at_css('input[name="reportable_id"]')['value']).to eq(report.id.to_s)
    end

    it 'a reported crew report is hidden from the next viewer' do
      report = report_by(reporter, note: 'Reported note')
      sign_in follower

      post reports_path, params: { reportable_type: 'SpotReport', reportable_id: report.id, reason: 'Spam' },
                         as: :turbo_stream

      expect(response.body).to include(%(target="spot_report_#{report.id}"))
      expect(Report.pending.where(reportable: report).count).to eq(1)

      view_spot_as(owner)
      expect(crew).to be_nil
      expect(response.body).not_to include('Reported note')
    end

    it 'shows Reported on one the viewer reported that an admin then allowed' do
      report = report_by(reporter)
      create(:report, reportable: report, user: follower, status: :dismissed)

      view_spot_as(follower)

      expect(crew_rows.sole.at_css('.m3-report-btn--done').text.squish).to include('Reported')
    end
  end

  describe 'the flag and the query count' do
    it 'flag off: no crew section' do
      flag_off!
      report_by(reporter, note: 'Hidden by flag')

      view_spot_as(owner)

      expect(crew).to be_nil
      expect(response.body).not_to include('Hidden by flag')
    end

    def with_avatar(user)
      user.avatar.attach(io: StringIO.new('img'), filename: 'avatar.png', content_type: 'image/png')
      user
    end

    # Every statement the page asks for, cache hits included (QueryCounter).
    def queries_for_spot_page(viewer)
      sign_in viewer
      get spot_path(spot) # absorbs one-off costs
      count = count_queries(cached: true) { get spot_path(spot) }
      expect(crew_rows).to be_present
      count
    end

    it 'query count is the same for 1 and 3 reports from 3 reporters' do
      viewer = create(:user)
      first = with_avatar(create(:user))
      viewer.follow(first)
      report_by(first)
      one = queries_for_spot_page(viewer)

      [with_avatar(create(:user)), create(:user)].each_with_index do |user, index|
        viewer.follow(user)
        create(:user).follow(user) # more followers do not cost more either
        report_by(user, at: (index + 1).hours.ago)
      end
      three = queries_for_spot_page(viewer)

      expect(crew_rows.size).to eq(3)
      expect(response.body.scan('<img class="m3-avatar"').size).to eq(2)
      expect(three).to eq(one)
    end
  end

  # QA (S2F-091): cases the criteria imply but the examples above do not name.
  describe 'QA: who else never sees a report' do
    it 'the follow must go from viewer to reporter: a reporter following the viewer is not enough' do
      reporter.follow(stranger)
      report_by(reporter, note: 'Wrong-way note')

      view_spot_as(stranger)

      expect(crew).to be_nil
      expect(response.body).not_to include('Wrong-way note')
    end

    it "a followed angler's report on another spot stays on that spot" do
      other = create(:spot, :public, users: [create(:user)])
      create(:spot_report, user: reporter, spot: other, note: 'Elsewhere note')

      view_spot_as(follower)

      expect(crew).to be_nil
      expect(response.body).not_to include('Elsewhere note')
    end

    it 'an admin who neither owns the spot nor follows the reporter sees none' do
      report_by(reporter, note: 'Admin-blind note')

      view_spot_as(create(:user, admin: true))

      expect(crew).to be_nil
      expect(response.body).not_to include('Admin-blind note')
    end

    it "a follower is turned away from the owner's private spot and never gets the note" do
      private_spot = create(:spot, users: [owner, reporter], visibility: :private_spot)
      create(:spot_report, user: reporter, spot: private_spot, note: 'Private-spot note')
      sign_in follower

      get spot_path(private_spot)

      expect(response).to redirect_to(spots_path) # record_not_found: same as an id that does not exist
      expect(response.body).not_to include('Private-spot note')
    end

    it 'a follower the spot was shared with sees the report there' do
      shared = create(:spot, users: [owner], visibility: :shared)
      create(:spot_share, spot: shared, user: follower)
      create(:spot_share, spot: shared, user: reporter)
      create(:spot_report, user: reporter, spot: shared, note: 'Shared-spot note')
      sign_in follower

      get spot_path(shared)

      expect(crew_rows.sole.text).to include('Shared-spot note')
    end

    it 'a report exactly inside the 7-day window still shows' do
      report_by(reporter, note: 'Six days 23 hours', at: 7.days.ago + 1.minute)

      view_spot_as(owner)

      expect(crew_rows.sole.text).to include('Six days 23 hours', '7 days ago')
    end

    it 'a follow edge that survives a block (either way) still shows nothing' do
      report_by(reporter, note: 'Lingering-follow note')
      Block.insert_all([{ blocker_id: reporter.id, blocked_id: follower.id, created_at: now, updated_at: now }])
      expect(follower.following?(reporter)).to be(true) # bypassed the severing callback on purpose

      view_spot_as(follower)
      expect(crew).to be_nil
      expect(response.body).not_to include('Lingering-follow note')

      Block.delete_all
      Block.insert_all([{ blocker_id: follower.id, blocked_id: reporter.id, created_at: now, updated_at: now }])
      get spot_path(spot)
      expect(crew).to be_nil
      expect(response.body).not_to include('Lingering-follow note')
    end

    it 'a co-owner who also follows the reporter sees the report once' do
      spot.users << follower
      report_by(reporter, note: 'Once only')

      view_spot_as(follower)

      expect(crew_rows.size).to eq(1)
      expect(response.body.scan('Once only').size).to eq(1)
    end

    it 'signed out: no spot page, no note' do
      report_by(reporter, note: 'Signed-out note')

      get spot_path(spot)

      expect(response.body).not_to include('Signed-out note', 'Recent bite reports')
    end

    it 'the reporter, once their report is under review, sees it only in their own list' do
      report = report_by(reporter, note: 'Mine under review')
      create(:report, reportable: report, user: stranger)

      view_spot_as(reporter)

      expect(crew).to be_nil
      expect(response.parsed_body.at_css('#own_bite_reports').text).to include('Mine under review')
    end
  end
end
