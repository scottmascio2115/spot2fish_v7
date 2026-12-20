# frozen_string_literal: true

require 'rails_helper'

# The welcome-back card (S2F-021): an angler back after 30+ quiet days sees a
# one-time card at the top of the "All" feed with what their crew logged while
# they were away (counts only, from WelcomeBack) and two next-step buttons.
RSpec.describe 'Feed welcome-back card', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 13, 12) }

  def angler(**attrs)
    create(:user, created_at: now - 1.year, **attrs)
  end

  # Back after 45 quiet days: the viewer's last catch was logged then.
  def returning_angler
    angler.tap { |user| log_catch(user, at: now - 45.days) }
  end

  def log_catch(user, at:, **attrs)
    create(:catch, :spotless, user: user, created_at: at, caught_at: at, **attrs)
  end

  def crew_member(viewer, name)
    angler(display_name: name).tap { |member| viewer.follow(member) }
  end

  def public_crew_catch(member, fish_name, at:)
    log_catch(member, at: at, public: true, fish: create(:fish, name: fish_name))
  end

  def public_crew_spot(member, name, at:)
    spot = create(:spot, :public, name: name, lat: 27.123456, long: -82.654321, city: 'Crewville')
    UserSpot.create!(user: member, spot: spot, created_at: at)
    spot
  end

  def card
    response.parsed_body.at_css('#welcome-back-card')
  end

  def feed_item_ids
    response.parsed_body.css('#feed_items [id]').map { |node| node['id'] }
  end

  def flag(on:)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:welcome_back, anything).and_return(on)
  end

  it 'shows the welcome-back card with crew counts and both actions to an angler back after 30 quiet days, ' \
     'with no locations or names' do
    travel_to now do
      viewer = returning_angler
      alice = crew_member(viewer, 'Crewmate Alice')
      bob = crew_member(viewer, 'Crewmate Bob')
      public_crew_catch(alice, 'Secret Snook', at: now - 20.days)
      public_crew_catch(alice, 'Secret Redfish', at: now - 10.days)
      public_crew_catch(bob, 'Secret Tarpon', at: now - 2.days)
      public_crew_spot(alice, 'Honey Hole Flats', at: now - 15.days)
      public_crew_spot(bob, 'Hidden Mangrove Cut', at: now - 3.days)
      sign_in viewer

      get feed_path

      expect(response).to have_http_status(:ok)
      expect(card).to be_present
      expect(card.text).to include('Welcome back!')
      expect(card.text.squish).to include('While you were away, your crew logged 3 catches and saved 2 spots.')

      log = card.at_css("a[href='#{new_catch_path}']")
      save = card.at_css("a[href='#{new_spot_path}']")
      expect(log.text.squish).to include('Log a catch')
      expect(log['class']).to eq('m3-btn m3-btn--filled')
      expect(log['data-turbo-frame']).to eq('_top')
      expect(save.text.squish).to include('Save a spot')
      expect(save['class']).to eq('m3-btn m3-btn--tonal')
      expect(save['data-turbo-frame']).to eq('_top')
      expect(card.css('a').size).to eq(2)

      # One client-side close button (S2F-024): no form, no request.
      expect(card['data-controller']).to eq('dismissible')
      close = card.css('button')
      expect(close.size).to eq(1)
      expect(close.first['type']).to eq('button')
      expect(close.first['aria-label']).to eq('Dismiss welcome back')
      expect(close.first['data-action']).to eq('dismissible#close')
      expect(close.first['class']).to eq('m3-btn m3-btn--text m3-next-step__close')
      expect(close.first.text.squish).to eq('close')
      expect(card.css('form')).to be_empty

      # Counts and the two buttons only: no coordinates, places, catches or anglers.
      html = card.to_html
      ['27.12', '-82.65', 'Honey Hole Flats', 'Hidden Mangrove Cut', 'Crewville', 'Secret Snook',
       'Secret Redfish', 'Secret Tarpon', 'Crewmate Alice', 'Crewmate Bob'].each do |leak|
        expect(html).not_to include(leak)
      end

      # Placed below the filter and above the composer.
      body = response.body
      expect(body.index('m3-feed__filter')).to be < body.index('id="welcome-back-card"')
      expect(body.index('id="welcome-back-card"')).to be < body.index('post_composer')
    end
  end

  # S2F-047: a labelled landmark, not a live region around interactive content.
  it 'renders the card as a labelled section, not a live region' do
    travel_to now do
      sign_in returning_angler

      get feed_path

      expect(response).to have_http_status(:ok)
      expect(card.name).to eq('section')
      expect(card['role']).to be_nil
      expect(card['aria-live']).to be_nil
      expect(card.css('[role], [aria-live]')).to be_empty
      expect(card['aria-labelledby']).to eq('welcome-back-title')
      title = response.parsed_body.css('#welcome-back-title')
      expect(title.size).to eq(1)
      expect(title.first.ancestors).to include(card)
      expect(title.first.text.squish).to eq('Welcome back!')

      # Closing focuses the always-rendered feed list.
      expect(card['data-dismissible-focus-target-value']).to eq('#feed_items')
      expect(response.parsed_body.css('#feed_items').size).to eq(1)
    end
  end

  it 'shows the quiet-crew copy and singular counts' do
    travel_to now do
      quiet = returning_angler
      crew_member(quiet, 'Idle Ian')
      sign_in quiet

      get feed_path

      expect(card.text.squish).to include('Your crew has been quiet. Be the first to log one.')
      expect(card.text).not_to include('While you were away')
      expect(card.at_css("a[href='#{new_catch_path}']").text).to include('Log a catch')
      expect(card.at_css("a[href='#{new_spot_path}']").text).to include('Save a spot')
      sign_out quiet

      singular = returning_angler
      member = crew_member(singular, 'Solo Sam')
      public_crew_catch(member, 'Lone Bass', at: now - 5.days)
      public_crew_spot(member, 'Lone Pond', at: now - 4.days)
      sign_in singular

      get feed_path

      expect(card.text.squish).to include('While you were away, your crew logged 1 catch and saved 1 spot.')
      expect(card.text).not_to include('quiet')
    end
  end

  it 'shows the card once per return' do
    viewer = nil
    travel_to now do
      viewer = returning_angler
      sign_in viewer

      get feed_path
      expect(card).to be_present
      expect(viewer.reload.welcome_back_seen_at).to eq(now)

      get feed_path
      expect(card).to be_nil
    end

    # Back to fishing: a catch logged a day later is new activity.
    travel_to now + 1.day do
      log_catch(viewer, at: Time.current)
      get feed_path
      expect(card).to be_nil
    end

    # Still under 30 days since that catch: no card.
    travel_to now + 30.days do
      get feed_path
      expect(card).to be_nil
    end

    # A full 30 quiet days after it: welcomed back again, once.
    travel_to now + 31.days do
      get feed_path
      expect(card).to be_present
      expect(viewer.reload.welcome_back_seen_at).to eq(now + 31.days)

      get feed_path
      expect(card).to be_nil
    end
  end

  it 'does not show or record the card for active anglers, filtered views, paged requests or when the flag is off' do
    travel_to now do
      active = angler.tap { |user| log_catch(user, at: now - 10.days) }
      sign_in active
      get feed_path
      expect(response).to have_http_status(:ok)
      expect(card).to be_nil
      expect(active.reload.welcome_back_seen_at).to be_nil
      sign_out active

      returning = returning_angler
      sign_in returning
      %w[posts my_spots public_spots catches videos spots].each do |type|
        get feed_path(type: type)
        expect(response).to have_http_status(:ok)
        expect(card).to be_nil
      end

      get feed_path(page: 1, seed: 7), as: :turbo_stream
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).not_to include('welcome-back-card')

      get feed_path(page: 2, seed: 7)
      expect(card).to be_nil

      expect(returning.reload.welcome_back_seen_at).to be_nil

      # Flag off: the old feed, and WelcomeBack is never asked.
      flag(on: false)
      allow(WelcomeBack).to receive(:new).and_call_original
      get feed_path
      expect(response).to have_http_status(:ok)
      expect(card).to be_nil
      expect(response.body).to include('m3-feed__filter')
      expect(WelcomeBack).not_to have_received(:new)
      expect(FeatureFlag).to have_received(:enabled?).with(:welcome_back, returning)
      expect(returning.reload.welcome_back_seen_at).to be_nil

      # Same angler with the flag on: welcomed (proves the cases above were not ineligible).
      flag(on: true)
      get feed_path
      expect(card).to be_present
    end
  end

  it 'leaves the composed feed and its seed/anchor pagination untouched' do
    travel_to now do
      viewer = returning_angler
      member = crew_member(viewer, 'Busy Bea')
      25.times { |i| create(:post, user: member, body: format('CREWPOST-%02d', i)) }
      3.times { |i| public_crew_catch(member, "Fish #{i}", at: now - (i + 1).days) }
      2.times { |i| public_crew_spot(member, "Spot #{i}", at: now - (i + 1).days) }
      sign_in viewer
      anchor = now.to_i

      get feed_path(seed: 4242, at: anchor)
      expect(card).to be_present
      with_card = feed_item_ids
      with_card_next = response.body[/data-infinite-scroll-url-value="([^"]*)"/, 1]

      get feed_path(seed: 4242, at: anchor)
      expect(card).to be_nil
      expect(feed_item_ids).to eq(with_card)
      expect(with_card).not_to be_empty
      expect(response.body[/data-infinite-scroll-url-value="([^"]*)"/, 1]).to eq(with_card_next)

      next_url = CGI.unescapeHTML(with_card_next)
      expect(next_url).to include('page=2', 'seed=4242', "at=#{anchor}")
    end
  end

  it 'adds a constant number of queries for 2 or 20 followed anglers' do
    travel_to now do
      viewer = returning_angler
      sign_in viewer
      crew = 0
      grow = lambda do |size|
        (size - crew).times do |i|
          member = crew_member(viewer, "Crew #{crew + i}")
          public_crew_catch(member, "Fish #{crew + i}", at: now - 3.days)
          public_crew_spot(member, "Spot #{crew + i}", at: now - 2.days)
        end
        crew = size
      end

      # Queries the card adds: the same seeded load with the card and without it.
      card_queries = lambda do
        viewer.update_column(:welcome_back_seen_at, nil)
        flag(on: true)
        shown = count_queries(cached: true) { get feed_path(seed: 9, at: now.to_i) }
        expect(card).to be_present
        flag(on: false)
        hidden = count_queries(cached: true) { get feed_path(seed: 9, at: now.to_i) }
        expect(card).to be_nil
        shown - hidden
      end

      grow.call(2)
      get feed_path(seed: 9, at: now.to_i) # warm-up
      small = card_queries.call
      expect(card_queries.call).to eq(small)
      grow.call(20)
      large = card_queries.call

      expect(large).to eq(small)
      expect(small).to be <= 8
      get feed_path(seed: 9, at: now.to_i)
    end
  end

  # QA (S2F-021): only both counts zero is "quiet"; one zero count still gets the counts sentence.
  it 'shows the counts sentence, not the quiet copy, when only one of the counts is zero' do
    travel_to now do
      spots_only = returning_angler
      public_crew_spot(crew_member(spots_only, 'Spotter Sue'), 'Only Spot', at: now - 4.days)
      sign_in spots_only
      get feed_path
      expect(card.text.squish).to include('While you were away, your crew logged 0 catches and saved 1 spot.')
      expect(card.text).not_to include('quiet')
      sign_out spots_only

      catches_only = returning_angler
      public_crew_catch(crew_member(catches_only, 'Caster Cal'), 'Only Fish', at: now - 4.days)
      sign_in catches_only
      get feed_path
      expect(card.text.squish).to include('While you were away, your crew logged 1 catch and saved 0 spots.')
      expect(card.text).not_to include('quiet')
    end
  end

  # QA (S2F-021): a non-HTML request to /feed never shows the card, so it must not record it as seen.
  it 'does not record the card as seen for a non-HTML request to the feed' do
    travel_to now do
      returning = returning_angler
      sign_in returning
      get catches_path # an HTML page first, so the JSON requests carry a signed-in session
      expect(response).to have_http_status(:ok)

      get feed_path(format: :json)
      expect(response).not_to have_http_status(:ok)
      get feed_path, headers: { 'Accept' => 'application/json' }
      expect(response).not_to have_http_status(:ok)
      expect(returning.reload.welcome_back_seen_at).to be_nil

      get feed_path
      expect(card).to be_present
    end
  end

  # QA (S2F-021): the iOS shell (:app variant) renders the same card from the same feed view.
  it 'shows the card in the iOS shell too, once' do
    travel_to now do
      returning = returning_angler
      sign_in returning

      get feed_path, headers: { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
      expect(response).to have_http_status(:ok)
      expect(card).to be_present
      expect(card.text).to include('Welcome back!')
      expect(returning.reload.welcome_back_seen_at).to eq(now)
    end
  end

  # QA (S2F-021): signed out, the feed redirects to sign-in and nothing is shown.
  it 'redirects a signed-out visitor without a card' do
    get feed_path
    expect(response).to redirect_to(new_user_session_path)
    expect(response.body).not_to include('welcome-back-card')
  end

  # QA (S2F-092): on the feed itself, a bite report in the last 30 days (even one
  # hidden for review) means no welcome-back card; an older one does not stop it.
  describe 'bite reports (QA S2F-092)' do
    def post_bite_report(user, at:)
      create(:spot_report, user: user, spot: create(:spot, :public), created_at: at)
    end

    it 'shows no card to a returning angler whose last 30 days hold only a bite report under review' do
      travel_to now do
        viewer = returning_angler
        report = post_bite_report(viewer, at: now - 10.days)
        create(:report, reportable: report, user: angler)
        sign_in viewer

        get feed_path

        expect(response).to have_http_status(:ok)
        expect(card).to be_nil
        expect(viewer.reload.welcome_back_seen_at).to be_nil
      end
    end

    it 'still shows the card when the bite report is older than 30 days' do
      travel_to now do
        viewer = angler.tap { |user| post_bite_report(user, at: now - 31.days) }
        sign_in viewer

        get feed_path

        expect(card).to be_present
        expect(viewer.reload.welcome_back_seen_at).to eq(now)
      end
    end
  end
end
