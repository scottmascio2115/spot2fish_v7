# frozen_string_literal: true

require 'rails_helper'

# "Your 2026 on the water" (S2F-240): GET /logbook/:year, the angler's own year,
# and the logbook's link to it.
RSpec.describe 'Season review', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }
  let(:gill) { create(:fish, name: 'Bluegill') }
  let(:spot) do
    create(:spot, users: [user], name: 'dawn cove', city: 'Stubhaven', state: 'Florida', country: 'Freedonia',
                  lat: 27.123456, long: -82.654321, text: 'SPOT-NOTES')
  end

  around { |example| travel_to(Time.utc(2026, 11, 15, 12)) { example.run } }

  def log(owner: user, on: Time.utc(2026, 6, 10, 12), **attributes)
    create(:catch, user: owner, caught_at: on,
                   fish: bass, spot: nil, bait_used: nil, length: nil, weight: nil, **attributes)
  end

  def open_season(year = 2026, as: user, **)
    sign_in as
    get("/logbook/#{year}", **)
  end

  def page = response.parsed_body.at_css('#season_review')

  def section(id) = page.at_css("##{id}")&.text&.squish

  # The counts of the "Catches by month" table, by row header.
  def months
    page.css('#season_months tbody tr').to_h do |row|
      [row.at_css('th').text.strip, row.at_css('td:last-child').text.to_i]
    end
  end

  def log_links = page.css("a[href='/logbook/catches/new']")

  # Every link under /logbook/ but the log button.
  def year_links = page.css('a[href^="/logbook/"]:not([href="/logbook/catches/new"])')

  def logbook_link(**)
    sign_in user
    get(catches_path, **)
    response.parsed_body.at_css('a[href^="/logbook/2"]')
  end

  def suspend!
    3.times { create(:report, reportable: create(:post, user: user)) }
  end

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:season_review, anything).and_return(false)
  end

  describe 'the full page' do
    it "sums up the angler's own year, private catches included" do
      best = log(spot: spot, length: 18, weight: 3.25, bait_used: 'green senko', public: false)
      log(spot: spot, length: 12, bait_used: 'Green  Senko', public: true, on: Time.utc(2026, 9, 1))
      log(fish: gill, bait_used: 'Worm', on: Time.utc(2026, 9, 2))
      log(on: Time.utc(2025, 9, 2), length: 40)
      open_season

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.title).to include('Your 2026 on the water')
      expect(page.css('h1').map { |node| node.text.squish }).to eq(['Your 2026 on the water'])
      expect(section('season_totals')).to eq('3 catches · 2 species')

      rows = page.css('#season_species li')
      expect(rows.map { |row| row.text.squish })
        .to eq(['Largemouth Bass · 2 catches Best: 18 in · 3.25 lb · Jun 10, 2026',
                'Bluegill · 1 catch No size logged yet'])
      expect(rows.map { |row| row.at_css('a')&.[]('href') }).to eq([catch_path(best), nil])

      expect(months.keys).to eq(%w[Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec])
      expect(months.reject { |_, count| count.zero? }).to eq('Jun' => 1, 'Sep' => 2)
      meters = page.css('#season_months meter')
      expect(meters.map { |meter| [meter['min'], meter['max'], meter['aria-hidden']] }.uniq).to eq([%w[0 2 true]])
      expect(meters.pluck('value')).to eq(%w[0 0 0 0 0 1 0 0 2 0 0 0])

      expect(section('season_top_spot')).to include('Dawn Cove', '2 catches')
      expect(page.at_css('#season_top_spot a')['href']).to eq(spot_path(spot))
      expect(section('season_baits')).to include('Green senko · 2 catches', 'Worm · 1 catch')
      expect(section('season_more')).to include('Missing a fish?')
      expect(log_links.sole.text.squish).to include('Log a catch')
    end

    it 'puts the cards in order' do
      3.times { log(spot: spot, bait_used: 'Worm') }
      open_season

      expect(page.css('.card').pluck('id'))
        .to eq(%w[season_totals season_species season_months season_top_spot season_baits season_more])
    end

    it 'leaves out the spot and the baits without any, and never says personal best' do
      3.times { |i| log(length: 10 + i) }
      open_season

      expect(page.css('#season_top_spot, #season_baits')).to be_empty
      expect(page.text).not_to match(/personal best|\bPB\b/i)
    end

    it "never counts another angler's catch at a co-owned spot" do
      co_owner = create(:user)
      spot.users << co_owner
      3.times { log(spot: spot, bait_used: 'Worm') }
      4.times { log(owner: co_owner, spot: spot, fish: gill, bait_used: 'SECRET-JIG', public: true) }
      open_season

      expect(section('season_totals')).to eq('3 catches · 1 species')
      expect(section('season_top_spot')).to include('3 catches')
      expect(months.values.sum).to eq(3)
      expect(response.body).not_to include('Bluegill', 'Secret-jig', 'SECRET-JIG')
    end

    it 'works with personal_bests off' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, anything).and_return(false)
      3.times { log(length: 12) }
      open_season

      expect(section('season_species')).to include('Best: 12 in')
    end

    it 'agrees with the date on the logbook card at New Year' do
      travel_to(Time.utc(2026, 1, 2, 12))
      3.times { |i| log(on: Time.utc(2025, 12, 31, 23, 59, 57 + i)) }
      4.times { |i| log(on: Time.utc(2026, 1, 1, 0, 0, i)) }
      sign_in user
      get catches_path
      cards = response.parsed_body.css('turbo-frame[id^="catch_"]').map { |card| card.text[/[A-Z][a-z]{2} \d+, \d{4}/] }
      expect(cards.tally).to eq('Dec 31, 2025' => 3, 'Jan 1, 2026' => 4)

      get '/logbook/2025'
      expect(months.reject { |_, count| count.zero? }).to eq('Dec' => 3)
      get '/logbook/2026'
      expect(months.reject { |_, count| count.zero? }).to eq('Jan' => 4)
    end

    # S2F-230: 8 pm on New Year's Eve in Chicago, 8 am on New Year's Day in Auckland.
    it "agrees with the date on the logbook card at New Year in the catch's own zone, and never shows the zone" do
      travel_to(Time.utc(2026, 1, 2, 12))
      3.times { log(on: Time.utc(2026, 1, 1, 2), caught_at_zone: 'America/Chicago', length: 20) }
      4.times { log(on: Time.utc(2025, 12, 31, 19), caught_at_zone: 'Pacific/Auckland', length: 20) }
      sign_in user
      get catches_path
      cards = response.parsed_body.css('turbo-frame[id^="catch_"]').map { |card| card.text[/[A-Z][a-z]{2} \d+, \d{4}/] }
      expect(cards.tally).to eq('Dec 31, 2025' => 3, 'Jan 1, 2026' => 4)

      { 2025 => ['Dec', 3, 'Dec 31, 2025'], 2026 => ['Jan', 4, 'Jan 1, 2026'] }.each do |year, (month, count, day)|
        get "/logbook/#{year}"
        expect(months.reject { |_, size| size.zero? }).to eq(month => count)
        expect(section('season_species')).to end_with(day)
        expect(response.body).not_to match(/Chicago|Auckland|caught_at_zone/)
      end
    end
  end

  describe 'the top spot and places' do
    it 'names no spot the angler does not own any more' do
      left = create(:spot, :public, users: [user, create(:user)], name: 'Leftbay')
      hidden = create(:spot, users: [user], name: 'Hiddenbay')
      gone = create(:spot, users: [user], name: 'Gonebay')
      [left, hidden, gone].each { |place| 2.times { log(spot: place) } }
      left.user_spots.find_by!(user: user).destroy!
      hidden.update_columns(deleted_at: Time.current)
      gone.destroy!
      open_season

      expect(section('season_totals')).to start_with('6 catches')
      expect(page.at_css('#season_top_spot')).to be_nil
      expect(response.body).not_to include('Leftbay', 'Hiddenbay', 'Gonebay')
    end

    it 'holds no place, coordinate or map' do
      3.times { log(spot: spot, notes: 'CATCH-NOTES') }
      open_season

      expect(section('season_top_spot')).to include('Dawn Cove')
      expect(response.body).not_to include('Stubhaven', 'Florida', 'Freedonia', 'SPOT-NOTES', 'CATCH-NOTES')
      expect(response.body).not_to match(/27\.12|82\.65/)
      expect(page.css('[data-controller~="map"], iframe, img, script')).to be_empty
    end

    it 'never names a spot that is only shared with the angler' do
      owner = create(:user)
      shared = create(:spot, users: [owner], name: 'Sharedbay', visibility: :shared)
      SpotShare.create!(spot: shared, user: user)
      3.times { log(spot: shared) }
      open_season

      expect(section('season_totals')).to start_with('3 catches')
      expect(page.at_css('#season_top_spot')).to be_nil
      expect(response.body).not_to include('Sharedbay')
    end

    it 'shows spot and bait names as text, never as markup' do
      spot.update_columns(name: '<i>cove</i>')
      3.times { log(spot: spot, bait_used: '<b>jig</b>') }
      open_season

      expect(page.css('i, b')).to be_empty
      expect(section('season_baits')).to include('<b>jig</b> · 3 catches')
    end
  end

  describe 'a thin year' do
    it '2 catches show the prompt, 3 show the summary' do
      log(spot: spot, bait_used: 'Worm')
      open_season
      expect(page.text).to include('You logged 1 catch in 2026.')

      log(spot: spot, bait_used: 'Worm')
      get '/logbook/2026'
      expect(page.text).to include('You logged 2 catches in 2026.')
      expect(page.css('[id^="season_"]')).to be_empty
      expect(page.text).not_to include('Dawn Cove', 'Worm', 'Missing a fish?')
      expect(log_links.sole.text.squish).to include('Log a catch')

      log
      get '/logbook/2026'
      expect(page.text).not_to include('You logged')
      expect(section('season_totals')).to start_with('3 catches')
    end

    it 'a year without catches' do
      open_season(2025)

      expect(response).to have_http_status(:ok)
      expect(page.at_css('h1').text.squish).to eq('Your 2025 on the water')
      expect(page.text).to include('No catches logged in 2025.')
      expect(page.text).not_to include('You logged')
      expect(log_links.size).to eq(1)
    end

    it 'no log button while posting is suspended' do
      suspend!
      log
      open_season
      expect(page.text).to include('You logged 1 catch in 2026.')
      expect(log_links).to be_empty

      2.times { log }
      get '/logbook/2026'
      expect(section('season_totals')).to start_with('3 catches')
      expect(page.text).not_to include('Missing a fish?')
      expect(log_links).to be_empty
    end
  end

  # S2F-241: users.season_review_seen_at, for the admin Season review panel.
  describe 'the opening, for the admin count' do
    let(:now) { Time.utc(2026, 11, 15, 12) }

    def seen_at = user.reload.season_review_seen_at

    it 'records the angler as having opened it' do
      3.times { log }
      # The sign-in itself saves the user, so it comes first.
      sign_in user
      get catches_path
      user.update_columns(updated_at: 1.day.ago)
      expect(seen_at).to be_nil

      expect { get '/logbook/2026' }.not_to(change { user.reload.updated_at })
      expect(response).to have_http_status(:ok)
      expect(section('season_totals')).to start_with('3 catches')
      expect(seen_at).to eq(now)
    end

    it 'records a thin year too' do
      open_season(2025)

      expect(page.text).to include('No catches logged in 2025.')
      expect(seen_at).to eq(now)
    end

    it 'does not record again within the hour' do
      open_season
      travel_to(now + 59.minutes)
      open_season
      expect(seen_at).to eq(now)

      travel_to(now + 1.hour)
      open_season(2025)
      expect(seen_at).to eq(now + 1.hour)
    end

    it 'records nothing on a 404 or with season_review off' do
      open_season(2024)
      expect(response).to have_http_status(:not_found)
      expect(seen_at).to be_nil

      flag_off!
      open_season
      expect(response).to have_http_status(:not_found)
      expect(seen_at).to be_nil
    end

    it 'records only the angler who opened it, and nobody from the logbook' do
      other = create(:user)
      log
      logbook_link
      expect(seen_at).to be_nil

      open_season
      expect(User.where.not(season_review_seen_at: nil)).to eq([user])
      expect(other.reload.season_review_seen_at).to be_nil
    end
  end

  # S2F-241: in the iPhone app the form must open as it does from any other log button. Hotwire Native
  # matches path plus query, every rule that matches adds its properties, and a later one wins.
  describe 'the log buttons in the iPhone app' do
    def ios_properties(url)
      matching = response.parsed_body['rules'].select do |rule|
        rule['patterns'].any? { |pattern| Regexp.new(pattern).match?(url) }
      end
      matching.pluck('properties').reduce({}, :merge)
    end

    it 'both log buttons open as a modal without pull-to-refresh under the served iOS rules' do
      3.times { log }
      buttons = [2026, 2025].to_h do |year|
        open_season(year)
        [year, page.css('a').select { |link| link.text.squish.end_with?('Log a catch') }.sole['href']]
      end

      get configurations_ios_v1_path
      buttons.each do |year, href|
        expect(ios_properties(href))
          .to include('context' => 'modal', 'pull_to_refresh_enabled' => false), "#{year}: #{href}"
      end
    end
  end

  describe 'links' do
    it 'the logbook links to last year in January and February for an angler with a catch dated last year, ' \
       'to this year from March' do
      log(on: Time.utc(2025, 12, 31, 23, 59))
      { [2026, 1, 1] => 2025, [2026, 2, 28] => 2025, [2026, 3, 1] => 2026, [2026, 12, 31] => 2026 }.each do |day, year|
        travel_to(Time.utc(*day, 12))
        link = logbook_link
        expect([link['href'], link.text.squish]).to match([season_review_path(year), /Your #{year} season\z/])
      end
    end

    it "in January an angler with no catch last year gets this year's link" do
      travel_to(Time.utc(2026, 1, 20))
      log(on: Time.utc(2026, 1, 1))
      log(on: Time.utc(2024, 12, 31, 23, 59))

      expect(logbook_link['href']).to eq('/logbook/2026')
    end

    it "in January a catch of New Year's Eve in the angler's zone links last year" do
      travel_to(Time.utc(2026, 1, 20))
      log(on: Time.utc(2026, 1, 1, 2), caught_at_zone: 'America/Chicago')

      expect(logbook_link['href']).to eq('/logbook/2025')
    end

    it 'sits above the species list, outside the catches frame' do
      log
      link = logbook_link
      species = response.parsed_body.at_css('#your_species')

      expect(link['class']).to eq('m3-btn m3-btn--tonal')
      expect(link.ancestors('turbo-frame')).to be_empty
      expect(link <=> species).to eq(-1)
    end

    it 'no link on an empty logbook or in a paged frame' do
      expect(logbook_link).to be_nil

      log
      expect(logbook_link).to be_present
      expect(logbook_link(headers: { 'Turbo-Frame' => 'catches' })).to be_nil
      expect(response.body).to include('Largemouth Bass')
    end

    it 'links to the other year' do
      open_season(2026)
      expect(year_links.map { |link| [link['href'], link.text.squish] })
        .to match([['/logbook/2025', /Your 2025 season\z/]])
      expect(page.css("a[href='#{catches_path}']").size).to eq(1)

      3.times { log(on: Time.utc(2025, 5, 5)) }
      get '/logbook/2025'
      expect(section('season_totals')).to start_with('3 catches')
      expect(year_links.pluck('href')).to eq(['/logbook/2026'])
      expect(page.css("a[href='#{catches_path}']").size).to eq(1)
    end
  end

  describe 'refusals' do
    it '404 for the year before last, next year and 0000' do
      %w[2024 2027 0000].each do |year|
        open_season(year)
        expect(response).to have_http_status(:not_found), year
        expect(response.body).to include('We couldn’t find that page')
        expect(page).to be_nil
      end
    end

    it '404 and no logbook link with season_review off' do
      3.times { log }
      flag_off!

      expect(logbook_link).to be_nil
      expect(response.body).to include('Largemouth Bass')
      expect(response.body).not_to include('Your 2026 season')
      [2025, 2026].each do |year|
        open_season(year)
        expect(response).to have_http_status(:not_found)
        expect(page).to be_nil
      end
    end

    # The first rollout stage, read from the environment as production does.
    it 'opens for an admin only while the flag is at admins' do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('FEATURE_SEASON_REVIEW', anything).and_return('admins')
      log
      expect(logbook_link).to be_nil
      open_season
      expect(response).to have_http_status(:not_found)

      user.update_columns(admin: true)
      expect(logbook_link).to be_present
      open_season
      expect(response).to have_http_status(:ok)
    end

    it 'signed out goes to sign-in' do
      get '/logbook/2026'

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'asks for the terms first' do
      user.update_columns(agreed_to_terms: false)
      open_season

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')
    end
  end
end
