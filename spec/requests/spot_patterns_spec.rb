# frozen_string_literal: true

require 'rails_helper'

# "What works here" (S2F-060): the panel on an own spot page, from the
# viewer's own catches at that spot.
RSpec.describe 'Spot patterns panel', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 6, 15, 12, 0, 0) }
  let(:user) { create(:user) }
  let(:spot) { create(:spot, users: [user], name: 'Dawn Cove') }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }
  let(:gill) { create(:fish, name: 'Bluegill') }
  let(:crappie) { create(:fish, name: 'Black Crappie') }

  around { |example| travel_to(now) { example.run } }

  def log(owner: user, bait: nil, at: 3.days.ago, **measures)
    create(:catch, user: owner, spot: spot, fish: bass, bait_used: bait, caught_at: at, length: nil, weight: nil,
                   **measures)
  end

  def panel
    response.parsed_body.at_css('#spot_patterns')
  end

  def panel_text
    panel&.text.to_s.squish
  end

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:spot_patterns, anything).and_return(false)
  end

  it 'shows the panel to an owner with three or more catches at the spot' do
    may = Time.zone.local(2026, 5, 3)
    9.times { |i| log(fish: bass, bait: i < 6 ? 'Green Pumpkin Senko' : 'spinnerbait', at: may) }
    log(fish: bass, bait: 'Spinnerbait', at: Time.zone.local(2025, 9, 9), length: 22, weight: 4.5)
    3.times { log(fish: gill, bait: 'nightcrawler', at: Time.zone.local(2025, 9, 1)) }
    log(fish: crappie, bait: ' ', at: 12.days.ago)
    log(fish: crappie, bait: 'nightcrawler ', at: 20.days.ago)

    sign_in user
    get spot_path(spot)

    expect(response).to have_http_status(:ok)
    expect(panel).to be_present
    text = panel_text
    expect(text).to include('What works here')
    expect(text).to include('Your 15 catches here')
    expect(text).to include('Largemouth Bass (10), Bluegill (3), Black Crappie (2)')
    expect(text).to include('Green pumpkin senko (6), Nightcrawler (4), Spinnerbait (4)')
    expect(text).to include('May, September')
    expect(text).to include('Personal best here: 22 in Largemouth Bass (Sep 9, 2025)')
    expect(text).to include('Last catch 12 days ago')
    expect(text).not_to include('Log 3 catches here')
  end

  it 'reads the personal best in pounds when only weights were logged, and says today for a catch today' do
    log(weight: 5.25, at: 30.days.ago)
    log(fish: gill, weight: 1.5, at: 2.days.ago)
    log(fish: gill, at: 1.hour.ago)

    sign_in user
    get spot_path(spot)

    expect(panel_text).to include('Personal best here: 5.25 lb Largemouth Bass (May 16, 2026)')
    expect(panel_text).to include('Last catch today')
  end

  # S2F-154: the spot ranks by weight once one catch there is weight-only.
  it 'personal best here is the weighed catch when the spot has a weight-only catch, in pounds' do
    log(weight: 5, at: Time.zone.local(2026, 6, 1))
    log(fish: gill, length: 9, at: 2.days.ago)
    log(fish: gill, at: 1.day.ago)

    sign_in user
    get spot_path(spot)

    expect(panel_text).to include('Personal best here: 5 lb Largemouth Bass (Jun 1, 2026)')

    log(fish: crappie, length: 20, weight: 6, at: Time.zone.local(2026, 6, 3))
    log(fish: crappie, length: 30, at: 1.day.ago)
    get spot_path(spot)

    expect(panel_text).to include('Personal best here: 6 lb Black Crappie (Jun 3, 2026)')
  end

  it 'personal best here reads in inches when every measured catch has a length' do
    log(length: 20, weight: 6, at: Time.zone.local(2026, 6, 3))
    log(fish: gill, length: 21, at: Time.zone.local(2026, 6, 4))
    log(fish: gill, at: 1.day.ago)

    sign_in user
    get spot_path(spot)

    expect(panel_text).to include('Personal best here: 21 in Bluegill (Jun 4, 2026)')
  end

  it 'leaves out the lines it has nothing for' do
    3.times { log(bait: '') }

    sign_in user
    get spot_path(spot)

    expect(panel_text).to include('Your 3 catches here')
    expect(panel_text).not_to include('Top baits')
    expect(panel_text).not_to include('Personal best')
  end

  it 'shows the empty state with the log-a-catch link below three catches' do
    sign_in user
    get spot_path(spot)
    expect(panel_text).to include('Log 3 catches here to see your patterns')
    expect(panel_text).to include("You've logged 0 here")

    log
    get spot_path(spot)
    expect(panel_text).to include("You've logged 1 here")

    log
    get spot_path(spot)
    expect(panel_text).to include("You've logged 2 here")
    link = panel.at_css("a[href='#{new_catch_path(spot_id: spot.id, from: 'spot_patterns')}']")
    expect(link).to be_present
    expect(link.text.squish).to include('Log a catch here')
    expect(link['class']).to include('m3-btn m3-btn--tonal')
    expect(panel_text).not_to include('Top species')
  end

  it 'a co-owner sees only their own catches' do
    co_owner = create(:user)
    spot.users << co_owner
    3.times { log(fish: bass, bait: 'Senko') }
    log(owner: co_owner, fish: crappie, bait: 'Minnow')

    sign_in co_owner
    get spot_path(spot)

    expect(panel_text).to include("You've logged 1 here")
    expect(panel_text).not_to include('Largemouth Bass')
    expect(panel_text).not_to include('Senko')

    sign_in user
    get spot_path(spot)
    expect(panel_text).to include('Your 3 catches here')
    expect(panel_text).not_to include('Black Crappie')
    expect(panel_text).not_to include('Minnow')
  end

  it "another angler's catches at the spot never count" do
    stranger = create(:user)
    3.times { log(owner: stranger, fish: crappie, bait: 'Minnow', length: 30) }
    2.times { log }

    sign_in user
    get spot_path(spot)

    expect(panel_text).to include("You've logged 2 here")
    expect(panel_text).not_to include('Black Crappie')
    expect(panel_text).not_to include('Minnow')
  end

  it 'a non-owner of a public or shared spot sees no panel' do
    viewer = create(:user)
    public_spot = create(:spot, :public, users: [user])
    shared_spot = create(:spot, :shared, users: [user])
    create(:spot_share, spot: shared_spot, user: viewer)
    [public_spot, shared_spot].each do |where|
      3.times { create(:catch, user: viewer, spot: where, fish: bass, caught_at: 2.days.ago) }
    end

    sign_in viewer
    [public_spot, shared_spot].each do |where|
      get spot_path(where)
      expect(response).to have_http_status(:ok)
      expect(panel).to be_nil
      expect(response.body).not_to include('What works here')
      expect(response.body).not_to include('Log 3 catches here')
    end
  end

  it 'hides the panel when spot_patterns is off' do
    3.times { log }
    flag_off!

    sign_in user
    get spot_path(spot)

    expect(response).to have_http_status(:ok)
    expect(panel).to be_nil
    expect(response.body).not_to include('What works here')
    expect(response.body).not_to include('Log 3 catches here')
    expect(response.body).to include('Dawn Cove')
  end

  it 'hides the empty state too when spot_patterns is off' do
    flag_off!

    sign_in user
    get spot_path(spot)

    expect(panel).to be_nil
  end

  it 'redirects a signed-out visitor to sign in' do
    get spot_path(spot)

    expect(response).to redirect_to(new_user_session_path)
  end

  it 'sends a user without terms to the EULA page' do
    user.update_column(:agreed_to_terms, false)
    sign_in user

    get spot_path(spot)

    expect(response).to redirect_to('/')
    expect(flash[:alert]).to eq('Please agree to terms and conditions.')
  end

  it 'keeps the page query count flat as catches at the spot grow' do
    species = [bass, gill, crappie]
    grown = 0
    grow = lambda do
      5.times do
        log(fish: species[grown % 3], bait: "Bait #{grown % 4}", length: 10 + grown, at: (grown + 1).days.ago)
        grown += 1
      end
    end

    sign_in user
    small, large = expect_flat_query_count(grow: grow) { get spot_path(spot) }
    expect(small).to include('Your 5 catches here')
    expect(large).to include('Your 10 catches here')
  end

  # QA (S2F-060): edges the examples above do not reach.
  describe 'edges' do
    def get_as(viewer, where = spot, headers: {})
      sign_in viewer
      get spot_path(where), headers: headers
    end

    it 'turns the empty state into the panel at exactly three catches' do
      2.times { log(bait: 'Senko') }
      get_as user
      expect(panel_text).to include("You've logged 2 here")
      expect(panel_text).not_to include('Your 2 catches here')

      log(bait: 'senko')
      get spot_path(spot)
      expect(panel_text).to include('Your 3 catches here')
      expect(panel_text).to include('Top baits: Senko (3)')
      expect(panel_text).not_to include('Log 3 catches here')
      expect(panel.at_css("a[href*='#{new_catch_path}']")).to be_nil
    end

    it "a co-owner with three catches sees a panel of their own, without the other owner's" do
      co_owner = create(:user)
      spot.users << co_owner
      5.times { log(fish: bass, bait: 'Senko', length: 25, at: 1.day.ago) }
      3.times { log(owner: co_owner, fish: crappie, bait: 'Minnow', at: Time.zone.local(2026, 3, 2)) }

      get_as co_owner

      expect(panel_text).to include('Your 3 catches here')
      expect(panel_text).to include('Top species: Black Crappie (3)')
      expect(panel_text).to include('Top baits: Minnow (3)')
      expect(panel_text).to include('Best months: March')
      expect(panel_text).not_to include('Personal best')
      expect(panel_text).to include('Last catch 4 months ago')
      expect(panel_text).not_to include('Largemouth Bass')
      expect(panel_text).not_to include('Senko')
    end

    it 'shows no panel to an admin looking at a spot they do not own' do
      admin = create(:user, :admin)
      public_spot = create(:spot, :public, users: [user])
      3.times { create(:catch, user: admin, spot: public_spot, fish: bass, caught_at: 1.day.ago) }

      get_as admin, public_spot

      expect(response).to have_http_status(:ok)
      expect(panel).to be_nil
    end

    it 'escapes a bait that looks like markup' do
      3.times { log(bait: '<script>alert(1)</script>') }

      get_as user

      expect(panel.at_css('script')).to be_nil
      expect(panel_text).to include('<script>alert(1)</script> (3)')
    end

    it 'renders no coordinates in the panel' do
      3.times { log(length: 12.5) }

      get_as user

      html = panel.to_html
      [spot.lat, spot.long, spot.display_lat(create(:user)),
       spot.display_long(create(:user))].compact.each do |coordinate|
        expect(html).not_to include(coordinate.to_s)
      end
      expect(panel.at_css('[data-controller~="map"]')).to be_nil
    end

    it 'formats lengths without trailing zeros and lists a single best month alone' do
      log(length: 18.5, at: Time.zone.local(2026, 4, 2))
      log(length: 20.0, at: Time.zone.local(2026, 4, 9))
      log(at: Time.zone.local(2026, 4, 20))

      get_as user

      expect(panel_text).to include('Personal best here: 20 in Largemouth Bass (Apr 9, 2026)')
      expect(panel_text).not_to include('20.0')
      expect(panel_text).to include('Best months: April Personal best')
    end

    it 'does not say today for a catch late on the previous day' do
      travel_back
      travel_to(Time.zone.local(2026, 6, 16, 0, 30, 0))
      3.times { log(at: Time.zone.local(2026, 6, 15, 23, 50, 0)) }

      get_as user

      expect(panel_text).not_to include('Last catch today')
      expect(panel_text).to include('Last catch 40 minutes ago')
    end

    it 'shows the panel in the native app (Turbo Native) variant' do
      3.times { log(bait: 'Senko') }

      get_as user, headers: { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

      expect(response).to have_http_status(:ok)
      expect(panel_text).to include('Your 3 catches here')
    end

    it 'sends a native user without terms to sign in, panel or not' do
      user.update_column(:agreed_to_terms, false)
      3.times { log }

      get_as user, headers: { 'User-Agent' => 'Turbo Native iOS' }

      expect(response).to redirect_to(new_user_session_path)
    end
  end

  # S2F-062: opening the panel (or its empty state) records the owner as
  # shown, for the admin "What works here" counts.
  describe 'recording an angler as shown' do
    def seen_at(angler = user) = angler.reload.spot_patterns_seen_at

    it 'records an owner as shown when the panel renders' do
      3.times { log }
      updated_at = user.reload.updated_at
      sign_in user

      get spot_path(spot)

      expect(panel_text).to include('Your 3 catches here')
      expect(seen_at).to eq(now)
      expect(user.reload.updated_at).to eq(updated_at)
    end

    it 'records the empty state as shown too' do
      co_owner = create(:user)
      spot.users << co_owner
      sign_in co_owner

      get spot_path(spot)

      expect(panel_text).to include("You've logged 0 here")
      expect(seen_at(co_owner)).to eq(now)
      expect(seen_at(user)).to be_nil
    end

    it 'does not write again within the hour' do
      sign_in user
      get spot_path(spot)

      travel_to(now + 59.minutes)
      statements = sql_queries { get spot_path(spot) }
      expect(statements.grep(/\A\s*UPDATE\b.*spot_patterns_seen_at/i)).to be_empty
      expect(seen_at).to eq(now)

      travel_to(now + 61.minutes)
      get spot_path(spot)
      expect(seen_at).to eq(now + 61.minutes)
    end

    it 'adds at most one UPDATE to the spot page' do
      sign_in user
      get spot_path(spot)
      travel_to(now + 30.minutes)
      quiet = sql_queries { get spot_path(spot) }
      travel_to(now + 2.hours)
      written = sql_queries { get spot_path(spot) }

      # One UPDATE, and nothing new besides: the write empties the per-request
      # query cache, so the view's cached ownership check is asked once more.
      update = 'UPDATE "users" SET "spot_patterns_seen_at" = $1 WHERE "users"."id" = $2'
      # The Light and moon card's own UPDATE (S2F-221) runs on every page view.
      light_times = a_string_matching(/\AUPDATE "user_spots" SET "light_times_seen_at"/)
      expect(quiet.grep(/\A\s*UPDATE/)).to match([light_times])
      expect(written.grep(/\A\s*UPDATE/)).to match([update, light_times])
      expect(written.uniq - quiet.uniq).to eq([update])
      expect(written.size - quiet.size).to be <= 2
    end

    it 'never records a non-owner of a public or shared spot' do
      viewer = create(:user)
      public_spot = create(:spot, :public, users: [user])
      shared_spot = create(:spot, :shared, users: [user])
      create(:spot_share, spot: shared_spot, user: viewer)
      admin = create(:user, :admin)

      [viewer, admin].each do |angler|
        sign_in angler
        [public_spot, shared_spot].each do |where|
          get spot_path(where)
          expect(response).to have_http_status(:ok) if angler == viewer
          expect(panel).to be_nil
        end
        expect(seen_at(angler)).to be_nil
      end
      expect(seen_at(user)).to be_nil
    end

    it 'records nothing when spot_patterns is off' do
      3.times { log }
      flag_off!
      sign_in user

      get spot_path(spot)

      expect(response).to have_http_status(:ok)
      expect(panel).to be_nil
      expect(seen_at).to be_nil
    end

    it 'records nothing for a signed-out visitor or a user without terms' do
      get spot_path(spot)
      expect(response).to redirect_to(new_user_session_path)

      user.update_column(:agreed_to_terms, false)
      sign_in user
      get spot_path(spot)
      expect(response).to redirect_to('/')

      expect(seen_at).to be_nil
    end
  end

  # QA (S2F-062): the real flag stages (admins, off) end to end through the
  # admin panel, the other catch paths a `from` could ride on, and the native
  # app variant.
  describe 'admin metric (QA)' do
    let(:now) { Time.zone.local(2026, 12, 9, 12) }
    let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
    let(:member) { create(:user) }
    let(:member_spot) { create(:spot, users: [member]) }
    let(:admin) { create(:user, :admin) }
    let(:admin_spot) { create(:spot, users: [admin]) }

    def flag_stage!(value)
      stub_const('ENV', ENV.to_h.merge('FEATURE_SPOT_PATTERNS' => value))
    end

    def link_catch(angler, spot, headers: {})
      sign_in angler
      get spot_path(spot), headers: headers
      get new_catch_path(spot_id: spot.id, from: 'spot_patterns'), headers: headers
      post catches_path, params: { from: 'spot_patterns',
                                   catch: { fish_id: bass.id, spot_id: spot.id, caught_at: now.iso8601 } },
                         headers: headers
      sign_out angler
    end

    def panel_tiles
      sign_in admin
      get admin_root_path
      response.parsed_body.css('#spot-patterns .admin-metric').to_h do |tile|
        [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
      end
    end

    it 'at the admins stage counts only the admin owner, never a member who follows a hand-made link' do
      flag_stage!('admins')
      member_spot
      admin_spot

      link_catch(member, member_spot)
      link_catch(admin, admin_spot)

      expect(member.reload.spot_patterns_seen_at).to be_nil
      expect(Catch.where(user: member).sole.logged_via).to be_nil
      expect(admin.reload.spot_patterns_seen_at).to eq(now)
      expect(Catch.where(user: admin).sole.logged_via).to eq('spot_patterns')
      # The admin is a real angler (not a test or house account), so counted.
      expect(panel_tiles).to eq('Anglers shown the panel' => '1', 'Catches from its link' => '1',
                                'Anglers who logged from it' => '1', 'Shown anglers who logged' => '100%')
    end

    it 'with the flag off the same journey records nothing and the panel stays at zeros' do
      flag_stage!('off')
      admin_spot

      link_catch(admin, admin_spot)

      expect(admin.reload.spot_patterns_seen_at).to be_nil
      expect(Catch.where(user: admin).sole.logged_via).to be_nil
      expect(panel_tiles).to eq('Anglers shown the panel' => '0', 'Catches from its link' => '0',
                                'Anglers who logged from it' => '0', 'Shown anglers who logged' => '0%')
    end

    it 'records and marks from the native app variant too' do
      link_catch(member, member_spot, headers: { 'User-Agent' => native_ua })

      expect(member.reload.spot_patterns_seen_at).to eq(now)
      expect(Catch.where(user: member).sole.logged_via).to eq('spot_patterns')
    end

    it 'the native catch form carries the hidden from field' do
      sign_in member

      get new_catch_path(spot_id: member_spot.id, from: 'spot_patterns'), headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.css('form[action="/catches"] input[type="hidden"][name="from"]').pluck('value'))
        .to eq(['spot_patterns'])
    end

    it 'a bite-mode catch keeps bite_mode even with from=spot_patterns' do
      sign_in member

      post bite_catches_path, params: { spot_id: member_spot.id, since: now.to_i, fish_id: bass.id,
                                        from: 'spot_patterns' },
                              headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }

      expect(Catch.where(user: member).sole.logged_via).to eq('bite_mode')
    end

    it 'a signed-out post with from=spot_patterns saves nothing' do
      expect do
        post catches_path, params: { from: 'spot_patterns', catch: { fish_id: bass.id, caught_at: now.iso8601 } }
      end.not_to change(Catch, :count)

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'opening a second own spot within the hour writes nothing; viewing another angler spot never refreshes it' do
      second = create(:spot, users: [member])
      public_spot = create(:spot, :public, users: [create(:user)])
      sign_in member

      get spot_path(member_spot)
      travel_to(now + 30.minutes)
      get spot_path(second)
      expect(member.reload.spot_patterns_seen_at).to eq(now)

      travel_to(now + 2.hours)
      get spot_path(public_spot)
      expect(response).to have_http_status(:ok)
      expect(member.reload.spot_patterns_seen_at).to eq(now)
    end
  end
end
