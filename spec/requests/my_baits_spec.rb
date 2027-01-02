# frozen_string_literal: true

require 'rails_helper'

# "Your baits" (S2F-250): GET /logbook/baits, what each bait in the angler's own
# logbook has caught, and the logbook's link to it.
RSpec.describe 'My baits', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }
  let(:gill) { create(:fish, name: 'Bluegill') }
  let(:spot) do
    create(:spot, users: [user], name: 'dawn cove', city: 'Stubhaven', state: 'Florida', country: 'Freedonia',
                  lat: 27.123456, long: -82.654321, text: 'SPOT-NOTES')
  end

  around { |example| travel_to(Time.utc(2026, 11, 15, 12)) { example.run } }

  def log(bait = 'Worm', owner: user, on: Time.utc(2026, 6, 10, 12), **attributes)
    create(:catch, user: owner, caught_at: on, bait_used: bait,
                   fish: bass, spot: nil, length: nil, weight: nil, **attributes)
  end

  def open_baits(as: user)
    sign_in as
    get '/logbook/baits'
  end

  def page = response.parsed_body.at_css('#my_baits')

  def rows = page.css('li.m3-species-summary__row').map { |row| row.text.squish }

  # Any way to the form, so a second, unmarked button cannot hide.
  def log_links = page.css("a[href*='/catches/new']")

  def logbook_link(**)
    sign_in user
    get(catches_path, **)
    response.parsed_body.at_css('a[href="/logbook/baits"]')
  end

  def suspend!
    3.times { create(:report, reportable: create(:post, user: user)) }
  end

  def flag_off!(flag = :my_baits)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(flag, anything).and_return(false)
  end

  describe 'the full page' do
    it 'sums up each bait, private catches included' do
      log('Green Senko', spot: spot, length: 14, public: false)
      log('green  senko', spot: spot, length: 18, weight: 3.25, public: true)
      log('GREEN SENKO', spot: create(:spot, users: [user]), fish: gill)
      log('Worm', fish: gill, weight: 0.5)
      open_baits

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.title).to include('Your baits')
      expect(page.css('h1').map { |node| node.text.squish }).to eq(['Your baits'])
      expect(rows).to eq(
        ['Green senko 3 catches · 2 spots 2 species: Largemouth Bass (2), Bluegill (1) Best month: Jun ' \
         'Biggest: Largemouth Bass, 18 in · 3.25 lb',
         'Worm 1 catch Species: Bluegill Biggest: Bluegill, 0.5 lb']
      )
      expect(log_links.sole.text.squish).to end_with('Log a catch')
      expect(page.css("a[href='#{catches_path}']").size).to eq(1)
    end

    it "never counts another angler's catch at a co-owned spot" do
      co_owner = create(:user)
      spot.users << co_owner
      log(spot: spot)
      4.times { log(owner: co_owner, spot: spot, fish: gill, public: true) }
      log('SECRET-JIG', owner: co_owner, spot: spot, public: true)
      open_baits

      expect(rows).to eq(['Worm 1 catch · 1 spot Species: Largemouth Bass No size logged yet'])
      expect(response.body).not_to match(/Bluegill|secret-jig/i)
    end

    it 'says baits are grouped as typed' do
      log('jig n minnow')
      log('jig & minnow')
      open_baits

      expect(page.text.squish).to include("Capitals and extra spaces don't matter. " \
                                          'Different spellings are listed separately, as you typed them.')
      expect(page.css('li strong').map(&:text)).to eq(['Jig & minnow', 'Jig n minnow'])
    end

    it 'shows a bait as the text the angler typed, never as markup' do
      log('<img src=x onerror=alert(1)>')
      open_baits

      expect(page.css('li img')).to be_empty
      expect(page.at_css('li strong').text).to eq('<img src=x onerror=alert(1)>')
    end

    it '2 catches show no best months, 3 do' do
      2.times { log(on: Time.utc(2026, 1, 5)) }
      open_baits
      expect(page.text).not_to include('Best month')

      log(on: Time.utc(2025, 2, 5))
      get '/logbook/baits'
      expect(rows.sole).to include('Best month: Jan')

      log(on: Time.utc(2025, 2, 6))
      get '/logbook/baits'
      expect(rows.sole).to include('Best months: Jan, Feb')
    end

    it 'names the biggest fish and links its catch' do
      log(length: 12)
      best = log(length: 24, weight: 5.5)
      open_baits

      link = page.at_css('li a')
      expect([link['href'], link.text.squish]).to eq([catch_path(best), 'Largemouth Bass, 24 in · 5.5 lb'])
      expect(rows.sole).to include('Biggest: Largemouth Bass')
      expect(page.text).not_to match(/personal best|\bPB\b/i)
    end

    it 'no size logged yet' do
      log
      open_baits

      expect(rows.sole).to end_with('No size logged yet')
      expect(page.css('li a')).to be_empty
      expect(page.text).not_to include('Biggest')
    end

    it 'holds no spot name, place, coordinate or zone' do
      3.times { log(spot: spot, notes: 'CATCH-NOTES', length: 12, caught_at_zone: 'America/Chicago') }
      open_baits

      expect(rows.sole).to include('3 catches · 1 spot ')
      expect(response.body).not_to match(/dawn cove|Stubhaven|Florida|Freedonia|SPOT-NOTES|CATCH-NOTES/i)
      expect(response.body).not_to match(/27\.12|82\.65|Chicago|caught_at_zone/)
      expect(page.css("a[href*='/spots'], [data-controller~='map'], iframe, img, script")).to be_empty
    end

    it '51 baits show 50 and say so, 50 say nothing' do
      50.times { |i| log(format('Bait %02d', i)) }
      open_baits
      expect(rows.size).to eq(50)
      expect(page.text).not_to include('Showing')

      log('Bait 50')
      get '/logbook/baits'
      expect(rows.size).to eq(50)
      expect(page.text.squish).to include('Showing the 50 baits with the most catches, of 51.')
    end

    it 'asks for nothing more with more baits, species and spots' do
      batch = 0
      sign_in user
      grow = lambda do
        batch += 1
        3.times { |i| log("Bait #{batch}-#{i}", fish: create(:fish), spot: create(:spot, users: [user]), length: 9) }
      end
      small, large = expect_flat_query_count(grow: grow) { get '/logbook/baits' }

      expect([small, large].map { |body| body.scan('m3-species-summary__row').size }).to eq([3, 6])
    end
  end

  describe 'no bait yet' do
    it 'without a bait says where to add one' do
      log(nil)
      log('  ')
      open_baits

      expect(response).to have_http_status(:ok)
      expect(page.at_css('h1').text.squish).to eq('Your baits')
      expect(page.text.squish)
        .to include('No baits in your logbook yet. ' \
                    'When you log or edit a catch, open Add details and fill in Bait / lure.')
      expect(page.css('li')).to be_empty
      expect(page.text).not_to include('Different spellings')
      expect(log_links.sole.text.squish).to end_with('Log a catch')
      expect(log_links.sole.ancestors('.m3-empty-state')).to be_empty
      expect(page.css("a[href='#{catches_path}']").size).to eq(1)
    end

    it 'names the form fields as the catch form does' do
      sign_in user
      get new_catch_path

      expect(response.parsed_body.at_css('.m3-catch-details__summary').text).to include('Add details')
      expect(response.body).to include('Bait / lure')
    end
  end

  it 'no log button while posting is suspended' do
    suspend!
    open_baits
    expect(page.text).to include('No baits in your logbook yet.')
    expect(log_links).to be_empty

    log
    get '/logbook/baits'
    expect(rows.size).to eq(1)
    expect(log_links).to be_empty
  end

  # S2F-251: users.my_baits_seen_at, for the admin My baits panel.
  describe 'the opening, for the admin count' do
    let(:now) { Time.utc(2026, 11, 15, 12) }

    def seen_at = user.reload.my_baits_seen_at

    it 'records the angler as having opened it' do
      log
      # The sign-in itself saves the user, so it comes first.
      sign_in user
      get catches_path
      user.update_columns(updated_at: 1.day.ago)
      expect(seen_at).to be_nil

      expect { get '/logbook/baits' }.not_to(change { user.reload.updated_at })
      expect(response).to have_http_status(:ok)
      expect(rows.size).to eq(1)
      expect(seen_at).to eq(now)
    end

    it 'records the page without baits too' do
      open_baits

      expect(page.text).to include('No baits in your logbook yet.')
      expect(seen_at).to eq(now)
    end

    it 'does not record again within the hour' do
      open_baits
      travel_to(now + 59.minutes)
      open_baits
      expect(seen_at).to eq(now)

      travel_to(now + 1.hour)
      open_baits
      expect(seen_at).to eq(now + 1.hour)
    end

    it 'records nothing with my_baits off' do
      flag_off!
      open_baits

      expect(response).to have_http_status(:not_found)
      expect(seen_at).to be_nil
    end

    it 'records nothing signed out or before the terms are agreed to' do
      get '/logbook/baits'
      expect(response).to redirect_to(new_user_session_path)

      user.update_columns(agreed_to_terms: false)
      open_baits
      expect(response).to redirect_to('/')
      expect(User.where.not(my_baits_seen_at: nil)).to be_empty
    end

    it 'records only the angler who opened it, and nobody from the logbook' do
      create(:user)
      log
      logbook_link
      expect(seen_at).to be_nil

      open_baits
      expect(User.where.not(my_baits_seen_at: nil)).to eq([user])
    end
  end

  # S2F-251: as the season page's buttons (season_reviews_spec.rb), the marked form keeps an address the iOS
  # rules match. They match path plus query, every rule that matches adds its properties, a later one wins.
  it 'the log button opens as a modal without pull-to-refresh under the served iOS rules' do
    open_baits
    href = log_links.sole['href']
    log
    get '/logbook/baits'
    expect(log_links.sole['href']).to eq(href)

    get configurations_ios_v1_path
    matching = response.parsed_body['rules'].select do |rule|
      rule['patterns'].any? { |pattern| Regexp.new(pattern).match?(href) }
    end
    expect(matching.pluck('properties').reduce({}, :merge))
      .to include('context' => 'modal', 'pull_to_refresh_enabled' => false), href
  end

  describe 'the logbook link' do
    it 'the logbook links to the page' do
      log(nil)
      link = logbook_link

      expect(link.text.squish).to end_with('Your baits')
      expect(link['class']).to eq('m3-btn m3-btn--tonal')
      expect(link.ancestors('turbo-frame')).to be_empty
      expect(link.previous_element['href']).to eq(season_review_path(2026))
    end

    it 'links there with season_review off too' do
      log
      flag_off!(:season_review)

      expect(logbook_link).to be_present
      expect(response.body).not_to include('Your 2026 season')
    end

    it 'no link on an empty logbook or in a paged frame' do
      expect(logbook_link).to be_nil

      log
      expect(logbook_link).to be_present
      expect(logbook_link(headers: { 'Turbo-Frame' => 'catches' })).to be_nil
      expect(response.body).to include('Largemouth Bass')
    end
  end

  describe 'refusals' do
    it '404 and no logbook link with my_baits off' do
      log
      flag_off!

      expect(logbook_link).to be_nil
      expect(response.body).to include('Largemouth Bass', 'Your 2026 season')
      open_baits
      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('We couldn’t find that page')
      expect(page).to be_nil
    end

    it 'signed out goes to sign-in' do
      get '/logbook/baits'

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'asks for the terms first' do
      user.update_columns(agreed_to_terms: false)
      open_baits

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')
    end
  end
end
