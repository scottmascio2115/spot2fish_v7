# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin', type: :request do
  describe 'authorization' do
    it 'redirects a guest to sign in' do
      get admin_root_path
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'redirects a non-admin to the root with an alert' do
      sign_in create(:user)
      get admin_root_path

      expect(response).to redirect_to(root_path)
      follow_redirect!
      expect(response.body).to include('Admin: Access Denied')
    end

    # /admin/sentry_test raises on purpose (to confirm Sentry wiring); only
    # admins should be able to trigger it, through the same gate as every
    # admin page.
    it 'refuses the Sentry test endpoint to a non-admin like every admin page' do
      sign_in create(:user)

      expect { get '/admin/sentry_test' }.not_to raise_error
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq('Admin: Access Denied')
    end

    it 'sends a guest hitting the Sentry test endpoint to sign in' do
      expect { get '/admin/sentry_test' }.not_to raise_error
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'still raises the Sentry test error for an admin' do
      sign_in create(:user, :admin)

      expect { get '/admin/sentry_test' }.to raise_error(RuntimeError, 'This is a test error for Sentry.')
    end

    it 'redirects the old /sentry_test address to /admin/sentry_test' do
      [nil, create(:user), create(:user, :admin)].each do |user|
        sign_in user if user

        expect { get '/sentry_test?lat=27.951234' }.not_to raise_error
        expect(response).to have_http_status(:moved_permanently)
        expect(response.location).to eq('http://www.example.com/admin/sentry_test')
      end
    end

    it 'gates the reports queue behind admin access' do
      sign_in create(:user)
      get admin_reports_path
      expect(response).to redirect_to(root_path)
    end

    it 'redirects a non-admin away from the engagement page' do
      sign_in create(:user)
      get admin_engagement_path

      expect(response).to redirect_to(root_path)
      expect(response.body).not_to include('Win-back email')
    end

    it 'gates the analytics pages behind admin access' do
      sign_in create(:user)
      get admin_ai_usage_path
      expect(response).to redirect_to(root_path)
    end
  end

  context 'as an admin' do
    let(:admin) { create(:user, :admin) }

    before { sign_in admin }

    describe 'dashboards' do
      it 'renders every admin page' do
        [admin_root_path, admin_ai_usage_path, admin_engagement_path,
         admin_funnel_path, admin_growth_path, admin_top_users_path,
         admin_new_users_path, admin_last_logged_in_path, admin_messages_path,
         admin_email_prospects_path].each do |path|
          get path
          expect(response).to have_http_status(:ok), "expected #{path} to be OK"
        end
      end
    end

    describe 'operations on the dashboard' do
      include QueueState

      it 'shows the queue as healthy when it is' do
        solid_queue_active
        register_queue_processes

        get admin_root_path

        expect(response.body).to include('Background jobs', 'Healthy', 'all on schedule')
        expect(response.body).not_to include('What is wrong')
      end

      it 'shows what is wrong when it is not' do
        solid_queue_active
        queue_job(:failed, job_class: 'UserWelcomeJob')
        recurring_task('prune_throttle_logs', schedule: '*/10 * * * *')

        get admin_root_path

        expect(response.body).to include('Unhealthy', 'What is wrong',
                                         'no Supervisor, Worker, Dispatcher, Scheduler process is registered',
                                         '1 failed job(s) are waiting in the failed table',
                                         'UserWelcomeJob (1)', 'prune_throttle_logs')
      end

      it 'says so where Solid Queue is not the job backend, and still shows the photo backlog' do
        get admin_root_path

        expect(response.body).to include('Solid Queue is not the job backend in this environment',
                                         'Unscreened Photos')
      end

      it 'is not shown to a member who is not an admin' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Background jobs')
      end
    end

    describe 'the win-back section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      # Wednesday 9 December 2026, noon: this week started Monday 7 December.
      let(:now) { Time.zone.local(2026, 12, 9, 12) }
      let(:winback_methods) { %i[weekly_active_anglers lapsed_anglers returned_anglers winback_series] }

      around { |example| travel_to(now) { example.run } }

      def log_catch(user, at:)
        create(:catch, :spotless, user: user, created_at: at)
      end

      def save_spot(user, at:)
        UserSpot.create!(user: user, spot: create(:spot), created_at: at)
      end

      # One angler in every lapsed bucket, plus one who came back this week
      # after 40 quiet days. Each has a recognisable name and email.
      def anglers_in_every_bucket
        anglers = { 2 => :catch, 10 => :spot, 45 => :catch, 75 => :spot, 120 => :catch }.map do |days, kind|
          angler = create(:user, display_name: "Angler#{days}Name", email: "angler#{days}@example.com")
          kind == :catch ? log_catch(angler, at: now - days.days) : save_spot(angler, at: now - days.days)
          angler
        end
        log_catch(anglers.first, at: now - 42.days) # quiet before its catch 2 days ago: came back
        anglers
      end

      def winback_section
        response.parsed_body.at_css('#winback')
      end

      def tile_value(section, label)
        tiles = section.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
        tiles[label]
      end

      it 'the win-back section on the dashboard shows active, lapsed and came-back counts' do
        stub_const('ENV', ENV.to_h.merge('FEATURE_LAPSED_ANGLERS_ADMIN' => 'admins'))
        anglers_in_every_bucket
        metrics = AdminMetrics.new
        lapsed = metrics.lapsed_anglers
        came_back = metrics.returned_anglers.values.last

        get admin_root_path

        section = winback_section
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('Active & lapsed anglers')
        expect(section.text).to include('Active = logged a catch, saved a spot or posted a bite report. ' \
                                        'Excludes test and house accounts.')
        expect(lapsed.values).to eq([2, 1, 1, 1])
        expect(came_back).to eq(1)
        lapsed.each { |label, count| expect(tile_value(section, label)).to eq(count.to_s), label }
        expect(tile_value(section, 'Came back this week')).to eq('1')
        chart = section.to_html
        expect(chart).to include('Chartkick', '"name":"Active"', '"name":"Came back"')
        # The chart card keeps the admin gutter below the metric grid (Visual round 1).
        expect(section.at_css('.admin-metric-grid + .admin-chart')['style']).to include('margin-top: 1.25rem')
        # The section sits right after the KPI grid, before the sign-up charts.
        expect(response.body.index('id="winback"')).to be < response.body.index('New Anglers')
        expect(response.body.index('Total Anglers')).to be < response.body.index('id="winback"')
      end

      it 'the came-back tile counts returning anglers, not everyone active this week' do
        stub_const('ENV', ENV.to_h.merge('FEATURE_LAPSED_ANGLERS_ADMIN' => 'admins'))
        anglers_in_every_bucket
        steady = create(:user, display_name: 'SteadyAngler', email: 'steady@example.com')
        log_catch(steady, at: now - 8.days) # never quiet for 30 days, so active but not "came back"
        log_catch(steady, at: now - 1.day)
        metrics = AdminMetrics.new
        expect(metrics.weekly_active_anglers.values.last).to eq(2)
        expect(metrics.returned_anglers.values.last).to eq(1)

        get admin_root_path

        expect(tile_value(winback_section, 'Came back this week')).to eq('1')
      end

      it 'the win-back section shows no per-angler details and stays admin-only' do
        anglers = anglers_in_every_bucket

        get admin_root_path

        section = winback_section
        expect(section).to be_present
        anglers.each do |angler|
          expect(section.to_html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}",
                                                 "/users/#{angler.id}")
        end
        expect(section.css('a, table, tr, li')).to be_empty

        sign_out admin
        sign_in create(:user)
        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Active &amp; lapsed anglers')
      end

      it 'the win-back section is hidden when lapsed_anglers_admin is off' do
        stub_const('ENV', ENV.to_h.merge('FEATURE_LAPSED_ANGLERS_ADMIN' => 'off'))
        anglers_in_every_bucket
        metrics = AdminMetrics.new
        allow(AdminMetrics).to receive(:new).and_return(metrics)
        winback_methods.each { |name| allow(metrics).to receive(name).and_call_original }

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(winback_section).to be_nil
        expect(response.body).not_to include('Active &amp; lapsed anglers', 'Came back this week')
        expect(response.body).to include('Total Anglers', 'New Anglers')
        # The catches sent late panel (S2F-204, never behind this flag) reads the
        # weekly active anglers, once; the win-back section itself runs nothing.
        (winback_methods - [:weekly_active_anglers]).each { |name| expect(metrics).not_to have_received(name) }
        expect(metrics).to have_received(:weekly_active_anglers).once
      end
    end

    describe 'the trophy notices section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 9, 12) }

      around { |example| travel_to(now) { example.run } }

      def trophy_section
        response.parsed_body.at_css('#trophy-notices')
      end

      def tiles(section)
        section.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      it 'the dashboard shows trophy notice counts only when trophy_beaten_notice is on' do
        anglers = [1, 3, 6].map do |days|
          create(:user, display_name: "Trophy#{days}Name", email: "trophy#{days}@example.com",
                        trophy_beaten_notified_at: now - days.days)
        end
        create(:catch, :spotless, user: anglers.first, created_at: now - 1.hour)

        get admin_root_path

        section = trophy_section
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('Trophy notices')
        expect(section.text.squish).to include('how many logged a catch, saved a spot or posted a bite report ' \
                                               'after the notice. Excludes test and house accounts.')
        expect(tiles(section)).to eq(
          'Notified (last 7 days)' => '3', 'Came back after notice' => '1', 'Came back %' => '33.3%'
        )
        anglers.each do |angler|
          expect(section.to_html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}")
        end
        expect(section.css('a, table, tr, li')).to be_empty

        # Off for this admin: no section and none of its queries.
        metrics = AdminMetrics.new
        allow(AdminMetrics).to receive(:new).and_return(metrics)
        allow(metrics).to receive(:trophy_notice_stats).and_call_original
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, admin).and_return(false)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(trophy_section).to be_nil
        expect(response.body).not_to include('Trophy notices')
        expect(response.body).to include('Total Anglers', 'New Anglers')
        expect(metrics).not_to have_received(:trophy_notice_stats)

        sign_out admin
        sign_in create(:user)
        get admin_root_path

        expect(response).to redirect_to(root_path)
      end
    end

    # Bite mode (S2F-040): admin-only, shown whatever the bite_mode flag stage.
    describe 'the bite mode section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 9, 12) }

      around { |example| travel_to(now) { example.run } }

      def bite_section
        response.parsed_body.at_css('#bite-mode')
      end

      def tiles(section)
        section.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def log_catches(user, count, via: nil)
        create_list(:catch, count, :spotless, user: user, created_at: now - 1.day, logged_via: via)
      end

      it 'dashboard shows the bite mode panel' do
        biter = create(:user, display_name: 'BiteName', email: 'biter@example.com')
        form_angler = create(:user, display_name: 'FormName', email: 'former@example.com')
        log_catches(biter, 2, via: 'bite_mode')
        log_catches(biter, 1)
        log_catches(form_angler, 4)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        section = bite_section
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('Bite mode')
        expect(section.text).to include('last 7 days', 'Excludes test and house accounts.')
        expect(tiles(section)).to eq(
          'Bite-mode catches' => '2', 'All catches' => '7', 'Bite-mode share' => '29%',
          'Anglers who used bite mode' => '1', 'Catches per angler who logged' => '3.5'
        )
        [biter, form_angler].each do |angler|
          expect(section.to_html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}")
        end
        expect(section.css('a, table, tr, li')).to be_empty
      end

      it 'shows the bite mode panel with its counts while bite_mode is off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:bite_mode, anything).and_return(false)
        log_catches(create(:user), 1, via: 'bite_mode')

        get admin_root_path

        expect(tiles(bite_section)).to eq(
          'Bite-mode catches' => '1', 'All catches' => '1', 'Bite-mode share' => '100%',
          'Anglers who used bite mode' => '1', 'Catches per angler who logged' => '1.0'
        )
      end

      # S2F-040 QA: end to end, a tap in bite mode and a form catch reach the panel.
      it 'counts a catch a member logs in bite mode and one from the form' do
        sign_out admin
        member = create(:user)
        spot = create(:spot, users: [member])
        fish = Fish.find_or_create_by!(name: 'Largemouth Bass')
        sign_in member
        post bite_catches_path, params: { spot_id: spot.id, since: now.to_i, fish_id: fish.id },
                                headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }
        post catches_path, params: { catch: { fish_id: fish.id, spot_id: spot.id, caught_at: now.iso8601,
                                              logged_via: 'bite_mode' } }
        expect(member.catches.order(:id).pluck(:logged_via)).to eq(['bite_mode', nil])
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles(bite_section)).to eq(
          'Bite-mode catches' => '1', 'All catches' => '2', 'Bite-mode share' => '50%',
          'Anglers who used bite mode' => '1', 'Catches per angler who logged' => '2.0'
        )
      end

      it 'refuses the dashboard, panel included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Bite mode')
      end
    end

    # What works here (S2F-062): admin-only, shown whatever the spot_patterns flag stage.
    describe 'the what works here section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 9, 12) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#spot-patterns')
      end

      def tiles(node)
        node.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def shown(**attrs)
        create(:user, **attrs).tap { |angler| angler.update_column(:spot_patterns_seen_at, now - 1.day) }
      end

      def log_catches(user, count, via: nil, spot: nil)
        if spot
          create_list(:catch, count, user: user, spot: spot, created_at: now - 1.day, logged_via: via)
        else
          create_list(:catch, count, :spotless, user: user, created_at: now - 1.day, logged_via: via)
        end
      end

      it 'dashboard shows the what works here panel' do
        logger = shown
        shown
        shown
        log_catches(logger, 2, via: 'spot_patterns')
        log_catches(logger, 1)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('What works here')
        expect(section.at_css('.admin-chart__hint').text.squish).to eq(
          'Anglers shown the panel on their own spot page, and catches logged from its Log a catch here link, ' \
          'in the last 7 days. Excludes test and house accounts.'
        )
        expect(tiles(section)).to eq(
          'Anglers shown the panel' => '3', 'Catches from its link' => '2',
          'Anglers who logged from it' => '1', 'Shown anglers who logged' => '33%'
        )
        ids = response.parsed_body.css('section.admin-section').pluck('id')
        # After the bite mode panel, with the catches sent late (S2F-204) and catch
        # times (S2F-230) panels between them.
        expect(ids.index('spot-patterns')).to eq(ids.index('catch-times') + 1)
        expect(ids.index('catch-times')).to eq(ids.index('late-catches') + 1)
        expect(ids.index('late-catches')).to eq(ids.index('bite-mode') + 1)
      end

      it 'what works here panel shows counts only' do
        logger = shown(display_name: 'PatternName', email: 'patterns@example.com')
        spot = create(:spot, users: [logger], name: 'Hidden Honey Hole', lat: 28.123456, long: -81.654321)
        log_catches(logger, 1, via: 'spot_patterns', spot: spot)

        get admin_root_path

        html = section.to_html
        expect(html).not_to include(logger.display_name, logger.email, "/profiles/#{logger.id}")
        expect(html).not_to include(spot.name, '28.12', '-81.65', "/spots/#{spot.id}")
        expect(section.css('a, table, tr, li')).to be_empty
      end

      it 'what works here panel shows zeros with spot_patterns off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:spot_patterns, anything).and_return(false)

        get admin_root_path

        expect(tiles(section)).to eq(
          'Anglers shown the panel' => '0', 'Catches from its link' => '0',
          'Anglers who logged from it' => '0', 'Shown anglers who logged' => '0%'
        )
      end

      # End to end in Ruby: a member opens their spot, follows the link and
      # saves, and the panel counts both.
      it 'counts a member shown the panel who logged a catch from its link' do
        sign_out admin
        member = create(:user)
        spot = create(:spot, users: [member])
        fish = Fish.find_or_create_by!(name: 'Largemouth Bass')
        sign_in member
        get spot_path(spot)
        link = response.parsed_body.at_css('#spot_patterns a.m3-btn')['href']
        get link
        from = response.parsed_body.at_css('input[name="from"]')['value']
        post catches_path, params: { from: from, catch: { fish_id: fish.id, spot_id: spot.id,
                                                          caught_at: now.iso8601 } }
        expect(member.catches.sole.logged_via).to eq('spot_patterns')
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles(section)).to eq(
          'Anglers shown the panel' => '1', 'Catches from its link' => '1',
          'Anglers who logged from it' => '1', 'Shown anglers who logged' => '100%'
        )
      end

      it 'refuses the dashboard, what works here included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('What works here')
      end
    end

    # Want to try (S2F-085): admin-only, shown whatever the want_to_try_spots flag stage.
    describe 'the want to try section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 9, 12) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#want-to-try')
      end

      def tiles(node)
        node.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def save_spot(owners, at:, marked: false, **attrs)
        create(:spot, users: Array(owners), created_at: at, want_to_try: marked, **attrs)
      end

      it 'dashboard shows the want to try panel' do
        scout, other_scout = create_list(:user, 2)
        save_spot([scout, other_scout], at: now - 1.day, marked: true)
        save_spot(scout, at: now - 20.days, marked: true)
        save_spot(scout, at: now - 2.days)
        save_spot(other_scout, at: now - 3.days)
        save_spot(create(:user, :smoke_test), at: now - 1.hour, marked: true)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('Want to try')
        expect(section.at_css('.admin-chart__hint').text.squish).to eq(
          "Spots anglers saved as places they haven't fished yet. Marked now is today's count; a spot leaves it " \
          'at its first catch. The 7-day figures are spots saved in the last 7 days. Excludes test and house accounts.'
        )
        expect(tiles(section)).to eq(
          'Spots marked now' => '2', 'Anglers with a marked spot' => '2', 'Spots saved in the last 7 days' => '3',
          'Of them, marked' => '1', 'Marked share of 7-day saves' => '33%'
        )
        # Rendered right after the what works here panel, before the trip forecast.
        ids = response.parsed_body.css('section.admin-section').pluck('id')
        expect(ids.index('want-to-try')).to eq(ids.index('spot-patterns') + 1)
        expect(ids.index('trip-forecast')).to eq(ids.index('want-to-try') + 1)
      end

      it 'want to try panel shows zeros with no marked spots' do
        save_spot(create(:user), at: now - 30.days)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(tiles(section)).to eq(
          'Spots marked now' => '0', 'Anglers with a marked spot' => '0', 'Spots saved in the last 7 days' => '0',
          'Of them, marked' => '0', 'Marked share of 7-day saves' => '0%'
        )
      end

      it 'want to try panel shows counts only' do
        scout = create(:user, display_name: 'ScoutName', email: 'scout@example.com')
        spot = save_spot(scout, at: now - 1.day, marked: true, name: 'Hidden Honey Hole',
                                lat: 28.123456, long: -81.654321)

        get admin_root_path

        html = section.to_html
        expect(tiles(section)['Spots marked now']).to eq('1')
        expect(html).not_to include(scout.display_name, scout.email, "/profiles/#{scout.id}")
        expect(html).not_to include(spot.name, '28.12', '-81.65', "/spots/#{spot.id}")
        expect(section.css('a, table, tr, li')).to be_empty
      end

      it 'shows the want to try panel with its counts while want_to_try_spots is off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:want_to_try_spots, anything).and_return(false)
        save_spot(create(:user), at: now - 1.day, marked: true)

        get admin_root_path

        expect(tiles(section)).to eq(
          'Spots marked now' => '1', 'Anglers with a marked spot' => '1', 'Spots saved in the last 7 days' => '1',
          'Of them, marked' => '1', 'Marked share of 7-day saves' => '100%'
        )
      end

      # End to end in Ruby: a member marks their spot on edit, and the panel
      # counts it as marked now.
      it 'counts a spot a member marks on edit' do
        sign_out admin
        member = create(:user)
        spot = save_spot(member, at: now - 1.day)
        sign_in member
        patch spot_path(spot), params: { spot: { want_to_try: '1' } }
        expect(spot.reload.want_to_try).to be(true)
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles(section)).to eq(
          'Spots marked now' => '1', 'Anglers with a marked spot' => '1', 'Spots saved in the last 7 days' => '1',
          'Of them, marked' => '1', 'Marked share of 7-day saves' => '100%'
        )
      end

      # QA (S2F-085): marking an old spot on edit counts it as marked now, but
      # its 7-day bucket follows when it was saved (the hint says so); unmarking
      # takes it back out.
      it 'counts an old spot marked on edit as marked now only, and drops it when unmarked' do
        sign_out admin
        member = create(:user)
        spot = save_spot(member, at: now - 10.days)
        sign_in member
        patch spot_path(spot), params: { spot: { want_to_try: '1' } }
        expect(spot.reload.want_to_try).to be(true)
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles(section)).to eq(
          'Spots marked now' => '1', 'Anglers with a marked spot' => '1', 'Spots saved in the last 7 days' => '0',
          'Of them, marked' => '0', 'Marked share of 7-day saves' => '0%'
        )

        sign_out admin
        sign_in member
        patch spot_path(spot), params: { spot: { want_to_try: '0' } }
        expect(spot.reload.want_to_try).to be(false)
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles(section)['Spots marked now']).to eq('0')
        expect(tiles(section)['Anglers with a marked spot']).to eq('0')
      end

      it 'refuses the dashboard, want to try included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Want to try')
      end
    end

    # Trip forecast (S2F-082): admin-only, shown whatever the trip_forecast flag stage.
    describe 'the trip forecast section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 9, 12) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#trip-forecast')
      end

      def tiles(node)
        node.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def shown(**attrs)
        create(:user, **attrs).tap { |angler| angler.update_column(:trip_forecast_seen_at, now - 1.day) }
      end

      it 'dashboard shows the trip forecast panel' do
        create(:catch, :spotless, user: shown, created_at: now - 1.day)
        shown
        shown
        shown(smoke_test: true)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('Trip forecast')
        expect(section.at_css('.admin-chart__hint').text.squish).to eq(
          'Anglers shown the forecast card on a trip page in the last 7 days, and how many of them logged a ' \
          'catch, saved a spot or posted a bite report in the same 7 days. Excludes test and house accounts.'
        )
        expect(tiles(section)).to eq(
          'Anglers shown a forecast' => '3', 'Of them, active' => '1', 'Shown anglers who were active' => '33%'
        )
        # Rendered right after the what works here panel and its want to try neighbour (S2F-085).
        ids = response.parsed_body.css('section.admin-section').pluck('id')
        expect(ids.index('trip-forecast')).to eq(ids.index('spot-patterns') + 2)
      end

      it 'trip forecast panel shows counts only' do
        angler = shown(display_name: 'ForecastName', email: 'forecast@example.com')
        spot = create(:spot, users: [angler], name: 'Hidden Honey Hole', lat: 28.123456, long: -81.654321)
        trip = create(:trip, name: 'Secret Lake Weekend', users: [angler], creator: angler,
                             start_date: now, end_date: now + 1.day)
        trip.spots << spot

        get admin_root_path

        html = section.to_html
        expect(tiles(section)['Of them, active']).to eq('1')
        expect(html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}")
        expect(html).not_to include(trip.name, "/trips/#{trip.id}")
        expect(html).not_to include(spot.name, '28.12', '-81.65', "/spots/#{spot.id}")
        expect(section.css('a, table, tr, li')).to be_empty
      end

      it 'trip forecast panel shows zeros with trip_forecast off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:trip_forecast, anything).and_return(false)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(tiles(section)).to eq(
          'Anglers shown a forecast' => '0', 'Of them, active' => '0', 'Shown anglers who were active' => '0%'
        )
      end

      # End to end in Ruby: a member opens a trip's forecast frame, then logs a
      # catch, and the panel counts them as shown and active.
      it 'counts a member shown the forecast who was active' do
        allow(NwsForecast).to receive(:for).and_return(NwsForecast::Result.new(status: :outside_coverage, periods: []))
        sign_out admin
        member = create(:user)
        trip = create(:trip, users: [member], creator: member, start_date: now, end_date: now + 1.day)
        trip.spots << create(:spot, users: [member])
        sign_in member
        get forecast_trip_path(trip)
        expect(response).to have_http_status(:ok)
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles(section)).to eq(
          'Anglers shown a forecast' => '1', 'Of them, active' => '1', 'Shown anglers who were active' => '100%'
        )
      end

      it 'refuses the dashboard, trip forecast included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Trip forecast')
      end
    end

    # Light and moon (S2F-221): admin-only, shown whatever the spot_light_times flag stage.
    describe 'the light and moon section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.utc(2026, 12, 9, 18) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#light-times')
      end

      def tiles(node)
        node.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def shown(next_day_catch: false, spot: {}, **attrs)
        angler = create(:user, **attrs)
        shown_spot = create(:spot, users: [angler], **spot)
        UserSpot.where(user: angler).update_all(light_times_seen_at: now - 3.days)
        create(:catch, user: angler, spot: shown_spot, created_at: now - 2.days) if next_day_catch
        shown_spot
      end

      it 'dashboard shows the light and moon panel' do
        shown(next_day_catch: true)
        2.times { shown }
        shown(next_day_catch: true, smoke_test: true)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('Light and moon')
        expect(section.at_css('.admin-chart__hint').text.squish).to eq(
          'Anglers shown the card on their own spot page in the last 7 days (latest recorded showing per spot), ' \
          'and how many logged a catch at that spot the next day. Showings from today and yesterday can still turn ' \
          'into a yes. Excludes test and house accounts.'
        )
        expect(tiles(section)).to eq(
          'Anglers shown the card' => '3', 'Logged a catch there the next day' => '1',
          'Shown anglers who logged' => '33%'
        )
        # Rendered right after the trip forecast panel.
        ids = response.parsed_body.css('section.admin-section').pluck('id')
        expect(ids.index('light-times')).to eq(ids.index('trip-forecast') + 1)
      end

      it 'light and moon panel shows counts only' do
        spot = shown(next_day_catch: true, display_name: 'MoonName', email: 'moon@example.com',
                     spot: { name: 'Hidden Honey Hole', lat: 28.123456, long: -81.654321 })
        angler = spot.users.first

        get admin_root_path

        html = section.to_html
        expect(tiles(section)['Logged a catch there the next day']).to eq('1')
        expect(html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}")
        expect(html).not_to include(spot.name, '28.12', '81.65', "/spots/#{spot.id}")
        expect(section.css('a, table, tr, li')).to be_empty
      end

      it 'light and moon panel shows zeros with spot_light_times off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:spot_light_times, anything).and_return(false)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(tiles(section)).to eq(
          'Anglers shown the card' => '0', 'Logged a catch there the next day' => '0',
          'Shown anglers who logged' => '0%'
        )
      end

      # End to end in Ruby: a member opens their spot, logs a catch there the
      # next day, and the panel counts both.
      it 'counts a member shown the card who logged a catch there the next day' do
        sign_out admin
        member = create(:user)
        spot = create(:spot, users: [member])
        sign_in member
        travel_to(now - 2.days)
        get spot_path(spot)
        travel_to(now - 1.day)
        post catches_path, params: { catch: { fish_id: create(:fish).id, spot_id: spot.id, caught_at: now - 1.day } }
        travel_to(now)
        expect(member.catches.sole.spot).to eq(spot)
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles(section)).to eq(
          'Anglers shown the card' => '1', 'Logged a catch there the next day' => '1',
          'Shown anglers who logged' => '100%'
        )
      end

      it 'refuses the dashboard, light and moon included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Light and moon')
      end
    end

    # Smart catch form (S2F-101): admin-only, shown whatever the smart_catch_form flag stage.
    describe 'the smart catch form section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 9, 12) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#smart-catch-form')
      end

      def tiles(node)
        node.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def log_catches(user, count, via: nil, **attrs)
        create_list(:catch, count, :spotless, user: user, created_at: now - 1.day, logged_via: via, **attrs)
      end

      it 'dashboard shows the smart catch form panel' do
        keeper = create(:user)
        other = create(:user)
        log_catches(keeper, 2, via: 'smart_form_kept')
        log_catches(keeper, 1, via: 'smart_form_changed')
        log_catches(keeper, 1, via: 'bite_mode')
        log_catches(other, 1)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('Smart catch form')
        expect(section.at_css('.admin-chart__hint').text.squish).to eq(
          'Form catches in the last 7 days, how many opened with a prefilled spot or bait, and how many kept it ' \
          'unchanged. Excludes test and house accounts.'
        )
        expect(tiles(section)).to eq(
          'Form catches' => '4', 'Prefilled form catches' => '3', 'Saved with prefill unchanged' => '2',
          'Prefill kept' => '67%', 'Catches per angler who logged' => '2.5'
        )
        # Rendered right after the what works here panel and its want to try (S2F-085), trip
        # forecast (S2F-082) and light and moon (S2F-221) neighbours.
        ids = response.parsed_body.css('section.admin-section').pluck('id')
        expect(ids.index('smart-catch-form')).to eq(ids.index('spot-patterns') + 4)
        expect(ids.index('trip-forecast')).to eq(ids.index('spot-patterns') + 2)
      end

      it 'smart catch form panel shows counts only' do
        angler = create(:user, display_name: 'PrefillName', email: 'prefill@example.com')
        spot = create(:spot, users: [angler], name: 'Hidden Honey Hole', lat: 28.123456, long: -81.654321)
        create(:catch, user: angler, spot: spot, created_at: now - 1.day, bait_used: 'Secret Spinnerbait',
                       logged_via: 'smart_form_kept')

        get admin_root_path

        html = section.to_html
        expect(tiles(section)['Saved with prefill unchanged']).to eq('1')
        expect(html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}")
        expect(html).not_to include(spot.name, 'Secret Spinnerbait', '28.12', '-81.65', "/spots/#{spot.id}")
        expect(section.css('a, table, tr, li')).to be_empty
      end

      it 'smart catch form panel shows zeros with smart_catch_form off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:smart_catch_form, anything).and_return(false)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(tiles(section)).to eq(
          'Form catches' => '0', 'Prefilled form catches' => '0', 'Saved with prefill unchanged' => '0',
          'Prefill kept' => '0%', 'Catches per angler who logged' => '0.0'
        )
      end

      # End to end in Ruby: a member opens the prefilled form, saves it as is,
      # and the panel counts it as kept.
      it 'counts a member\'s catch saved from the prefilled form' do
        sign_out admin
        member = create(:user)
        spot = create(:spot, users: [member])
        fish = Fish.find_or_create_by!(name: 'Largemouth Bass')
        create(:catch, user: member, fish: fish, spot: spot, caught_at: now - 1.hour, created_at: now - 1.hour,
                       bait_used: 'Wacky Senko')
        sign_in member
        get new_catch_path
        prefill = response.parsed_body.css('input[name^="prefill["]').to_h do |input|
          [input['name'][/\[(.+)\]/, 1], input['value']]
        end
        post catches_path, params: { prefill: prefill, catch: { fish_id: fish.id, spot_id: spot.id,
                                                                bait_used: 'Wacky Senko', caught_at: now.iso8601 } }
        expect(Catch.where(user: member).order(:id).last.logged_via).to eq('smart_form_kept')
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles(section)).to eq(
          'Form catches' => '2', 'Prefilled form catches' => '1', 'Saved with prefill unchanged' => '1',
          'Prefill kept' => '100%', 'Catches per angler who logged' => '2.0'
        )
      end

      it 'refuses the dashboard, smart catch form included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Smart catch form')
      end
    end

    # Personal bests (S2F-153): admin-only, shown whatever the personal_bests flag stage.
    describe 'the personal bests section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      # Wednesday 9 December 2026, noon: this week started Monday 7 December.
      let(:now) { Time.zone.local(2026, 12, 9, 12) }
      let(:this_week) { Date.new(2026, 12, 7) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#personal-bests')
      end

      def tiles(node)
        node.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def table_rows(node)
        node.css('table tbody tr').map { |row| row.css('td').map { |cell| cell.text.strip } }
      end

      def log_catch(user, at: now - 1.day, via: nil, length: nil, weight: nil)
        create(:catch, :spotless, user: user, created_at: at, logged_via: via, length: length, weight: weight)
      end

      it 'dashboard shows the personal bests panel with 7-day tiles and the weekly table' do
        measurer = create(:user)
        other = create(:user)
        2.times { log_catch(measurer, length: 18) }
        log_catch(measurer)
        log_catch(measurer, via: 'bite_mode')
        log_catch(other, weight: 2.4)
        log_catch(other, at: now - 8.days, length: 12) # last week, outside the 7 days
        log_catch(create(:user, :official), length: 30)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('Personal bests')
        expect(section.at_css('.admin-chart__hint').text.squish).to eq(
          'New catches in the last 7 days (bite mode left out of the share) and how many were saved with a ' \
          'length or weight. Excludes test and house accounts.'
        )
        expect(tiles(section)).to eq(
          'Form catches' => '4', 'With a length or weight' => '3', 'Share with a size' => '75%',
          'Catches per angler who logged' => '2.5'
        )
        expect(section.at_css('h3.admin-chart__title').text.strip).to eq('By week')
        expect(section.css('table.m3-table thead th').map { |th| th.text.strip }).to eq(
          ['Week of', 'Form catches', 'With a size', 'Share', 'Catches per angler who logged']
        )
        rows = table_rows(section)
        expect(rows.size).to eq(AdminMetrics::WINBACK_WEEKS)
        # Newest week first: this week's catches, then last week's single sized one.
        expect(rows.first).to eq([this_week.to_fs(:long), '4', '3', '75%', '2.5'])
        expect(rows.second).to eq([(this_week - 1.week).to_fs(:long), '1', '1', '100%', '1.0'])
        expect(rows.last.first).to eq((this_week - 11.weeks).to_fs(:long))
        # Rendered right after the smart catch form panel.
        ids = response.parsed_body.css('section.admin-section').pluck('id')
        expect(ids.index('personal-bests')).to eq(ids.index('smart-catch-form') + 1)
        # Then the season review panel (S2F-241), my baits (S2F-251), then the bite reports.
        expect(ids.index('season-review')).to eq(ids.index('personal-bests') + 1)
        expect(ids.index('my-baits')).to eq(ids.index('season-review') + 1)
        expect(ids.index('bite-reports')).to eq(ids.index('my-baits') + 1)
      end

      it 'personal bests panel shows zeros with no catches' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, anything).and_return(false)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(tiles(section)).to eq(
          'Form catches' => '0', 'With a length or weight' => '0', 'Share with a size' => '0%',
          'Catches per angler who logged' => '0.0'
        )
        rows = table_rows(section)
        expect(rows.size).to eq(AdminMetrics::WINBACK_WEEKS)
        expect(rows.map { |row| row.drop(1) }).to all(eq(%w[0 0 0% 0.0]))
      end

      it 'personal bests panel shows counts only' do
        angler = create(:user, display_name: 'MeasureName', email: 'measure@example.com')
        spot = create(:spot, users: [angler], name: 'Hidden Honey Hole', lat: 28.123456, long: -81.654321)
        fish = create(:fish, name: 'Secretfin Trout')
        create(:catch, user: angler, spot: spot, fish: fish, created_at: now - 1.day, bait_used: 'Secret Spinnerbait',
                       length: 21.5, weight: 4.25)

        get admin_root_path

        html = section.to_html
        expect(tiles(section)['With a length or weight']).to eq('1')
        expect(html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}")
        expect(html).not_to include(spot.name, 'Secretfin Trout', 'Secret Spinnerbait', '28.12', '-81.65',
                                    "/spots/#{spot.id}", '21.5', '4.25')
        expect(section.css('a, li, img')).to be_empty
      end

      it 'refuses the dashboard, personal bests included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Personal bests')
      end

      # QA (S2F-153): the panel is the same with the flag on as with it off.
      it 'shows the personal bests panel with the personal_bests flag on too' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, anything).and_return(true)
        log_catch(create(:user), length: 9)

        get admin_root_path

        expect(tiles(section)).to eq(
          'Form catches' => '1', 'With a length or weight' => '1', 'Share with a size' => '100%',
          'Catches per angler who logged' => '1.0'
        )
        expect(table_rows(section).size).to eq(AdminMetrics::WINBACK_WEEKS)
      end

      it 'sends a signed-out visitor to sign in without the panel' do
        sign_out admin

        get admin_root_path

        expect(response).to redirect_to(new_user_session_path)
        expect(response.body).not_to include('Personal bests')
      end
    end

    # Season review (S2F-241): admin-only, shown whatever the season_review flag stage.
    describe 'the season review section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 30, 12) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#season-review')
      end

      def tiles
        section.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def opened(**attrs)
        create(:user, **attrs).tap { |angler| angler.update_column(:season_review_seen_at, now - 20.days) }
      end

      it 'dashboard shows the season review panel' do
        logger = opened
        2.times { opened }
        create_list(:catch, 2, :spotless, user: logger, created_at: now - 20.days, logged_via: 'season_review')
        create(:catch, :spotless, user: logger, created_at: now - 1.day)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section.at_css('.admin-section__title').text.strip).to eq('Season review')
        expect(section.at_css('.admin-chart__hint').text.squish).to eq(
          'Anglers who opened their season page, and catches logged from its Log a catch button, in the last ' \
          '28 days. A catch kept on the phone without signal is not marked. Excludes test and house accounts.'
        )
        expect(tiles).to eq(
          'Anglers who opened it' => '3', 'Catches from its link' => '2',
          'Anglers who logged from it' => '1', 'Openers who logged' => '33%'
        )
      end

      it 'season review panel shows zeros with season_review off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:season_review, anything).and_return(false)

        get admin_root_path

        expect(tiles).to eq(
          'Anglers who opened it' => '0', 'Catches from its link' => '0',
          'Anglers who logged from it' => '0', 'Openers who logged' => '0%'
        )
      end

      it 'season review panel shows counts only' do
        angler = opened(display_name: 'SeasonName', email: 'season@example.com')
        spot = create(:spot, users: [angler], name: 'Hidden Honey Hole', lat: 28.123456, long: -81.654321)
        create(:catch, user: angler, spot: spot, created_at: now - 1.day, logged_via: 'season_review')

        get admin_root_path

        expect(tiles['Catches from its link']).to eq('1')
        html = section.to_html
        expect(html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}")
        expect(html).not_to include(spot.name, '28.12', '-81.65', "/spots/#{spot.id}")
        expect(section.css('a, table, tr, li')).to be_empty
      end

      # The whole path: a member opens the page, follows its button and saves.
      it 'counts a member who opened the page and logged a catch from it' do
        sign_out admin
        member = create(:user)
        sign_in member
        get season_review_path(2026)
        get response.parsed_body.at_css('#season_review a.m3-btn--filled')['href']
        from = response.parsed_body.at_css('input[name="from"]')['value']
        post catches_path, params: { from: from, catch: { fish_id: create(:fish).id, caught_at: now.iso8601 } }
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles.values).to eq(%w[1 1 1 100%])
      end

      it 'refuses the dashboard, season review included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Season review')
      end
    end

    # My baits (S2F-251): admin-only, shown whatever the my_baits flag stage.
    describe 'the my baits section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 30, 12) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#my-baits')
      end

      def tiles
        section.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def opened(**attrs)
        create(:user, **attrs).tap { |angler| angler.update_column(:my_baits_seen_at, now - 20.days) }
      end

      it 'dashboard shows the my baits panel' do
        logger = opened
        2.times { opened }
        create_list(:catch, 2, :spotless, user: logger, created_at: now - 20.days, logged_via: 'my_baits')
        create(:catch, :spotless, user: logger, created_at: now - 1.day)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section.at_css('.admin-section__title').text.strip).to eq('My baits')
        expect(section.at_css('.admin-chart__hint').text.squish).to eq(
          'Anglers who opened Your baits, and catches logged from its Log a catch button, in the last ' \
          '28 days. A catch kept on the phone without signal is not marked. Excludes test and house accounts.'
        )
        expect(tiles).to eq(
          'Anglers who opened it' => '3', 'Catches from its link' => '2',
          'Anglers who logged from it' => '1', 'Openers who logged' => '33%'
        )
      end

      it 'my baits panel shows zeros with my_baits off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:my_baits, anything).and_return(false)

        get admin_root_path

        expect(tiles).to eq(
          'Anglers who opened it' => '0', 'Catches from its link' => '0',
          'Anglers who logged from it' => '0', 'Openers who logged' => '0%'
        )
      end

      it 'my baits panel shows counts only' do
        angler = opened(display_name: 'BaitName', email: 'baits@example.com')
        spot = create(:spot, users: [angler], name: 'Hidden Honey Hole', lat: 28.123456, long: -81.654321)
        create(:catch, user: angler, spot: spot, created_at: now - 1.day,
                       bait_used: 'Secret Senko', logged_via: 'my_baits')

        get admin_root_path

        expect(tiles['Catches from its link']).to eq('1')
        html = section.to_html
        expect(html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}")
        expect(html).not_to include('Secret Senko', spot.name, '28.12', '-81.65', "/spots/#{spot.id}")
        expect(section.css('a, table, tr, li')).to be_empty
      end

      # The whole path: a member opens the page, follows its button and saves.
      it 'counts a member who opened the page and logged a catch from it' do
        sign_out admin
        member = create(:user)
        sign_in member
        get my_baits_path
        get response.parsed_body.at_css('#my_baits a.m3-btn--filled')['href']
        from = response.parsed_body.at_css('input[name="from"]')['value']
        post catches_path, params: { from: from, catch: { fish_id: create(:fish).id, caught_at: now.iso8601 } }
        sign_out member
        sign_in admin

        get admin_root_path

        expect(tiles.values).to eq(%w[1 1 1 100%])
      end

      it 'refuses the dashboard, my baits included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('My baits')
      end
    end

    # Catches sent late (S2F-204): admin-only, shown whatever the offline_catch_queue flag stage.
    describe 'the catches sent late section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      # Wednesday 9 December 2026, noon: this week started Monday 7 December.
      let(:now) { Time.zone.local(2026, 12, 9, 12) }
      let(:this_week) { Date.new(2026, 12, 7) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#late-catches')
      end

      def tiles
        section.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def table_rows
        section.css('table tbody tr').map { |row| row.css('td').map { |cell| cell.text.strip } }
      end

      def log_catch(user, at: now - 1.day, late: false)
        create(:catch, :spotless, user: user, created_at: at, sent_late: late)
      end

      it 'dashboard shows the catches sent late panel' do
        late_angler = create(:user)
        2.times { log_catch(late_angler, late: true) }
        5.times { log_catch(create(:user)) }
        log_catch(create(:user), at: now - 8.days, late: true) # outside the 7 days
        log_catch(create(:user, :official), late: true)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section.at_css('.admin-section__title').text.strip).to eq('Catches sent late')
        expect(section.at_css('.admin-chart__hint').text).to include('last 7 days', 'Excludes test and house accounts.')
        expect(tiles).to eq('Catches sent late' => '2', 'Share of all catches' => '29%', # 2 of 7
                            'Anglers who sent one' => '1')
        # Rendered right after the bite mode panel.
        ids = response.parsed_body.css('section.admin-section').pluck('id')
        expect(ids.index('late-catches')).to eq(ids.index('bite-mode') + 1)
      end

      it 'catches sent late panel lists 12 weeks, newest first' do
        first, second = create_list(:user, 2)
        2.times { log_catch(first, late: true) }
        log_catch(second)
        log_catch(second, at: now - 2.weeks, late: true)
        # Active without a catch: in the weekly active anglers only.
        UserSpot.create!(user: create(:user), spot: create(:spot), created_at: now - 1.day)

        get admin_root_path

        expect(section.css('table.m3-table thead th').map { |th| th.text.strip })
          .to eq(['Week of', 'Catches sent late', 'All catches', 'Weekly active anglers'])
        weeks = Array.new(12) { |back| (this_week - back.weeks).to_fs(:long) }
        expect(table_rows.map(&:first)).to eq(weeks)
        expect(table_rows.map { |row| row.drop(1) })
          .to eq([%w[2 3 3], %w[0 0 0], %w[1 1 1]] + Array.new(9) { %w[0 0 0] })
      end

      it 'puts the weekly table in a scroll box the keyboard can reach' do
        get admin_root_path

        wrap = section.at_css('.m3-table-wrap')
        expect(wrap.at_css('table')).to be_present
        expect([wrap['tabindex'], wrap['role'], wrap['aria-label']])
          .to eq(['0', 'region', 'Catches sent late by week'])
      end

      it 'shows the panel, all zeros, with offline_catch_queue off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:offline_catch_queue, anything).and_return(false)

        get admin_root_path

        expect(tiles.values).to eq(%w[0 0% 0])
        expect(table_rows.map { |row| row.drop(1) }).to eq(Array.new(12) { %w[0 0 0] })
      end

      it 'catches sent late panel shows counts only' do
        angler = create(:user, display_name: 'LateName', email: 'late@example.com')
        spot = create(:spot, users: [angler], name: 'Hidden Honey Hole', lat: 28.123456, long: -81.654321)
        fish = create(:fish, name: 'Secretfin Trout')
        create(:catch, user: angler, spot: spot, fish: fish, created_at: now - 1.day, sent_late: true,
                       bait_used: 'Secret Spinnerbait', length: 21.5, weight: 4.25)

        get admin_root_path

        expect(tiles['Catches sent late']).to eq('1')
        html = section.to_html
        expect(html).not_to include(angler.display_name, angler.email)
        expect(html).not_to include(spot.name, 'Secretfin Trout', 'Secret Spinnerbait')
        expect(html).not_to include('28.12', '-81.65', '21.5', '4.25')
        expect(section.css('a, li, img')).to be_empty
      end

      it 'refuses the dashboard, catches sent late included, to a member and a visitor' do
        sign_out admin
        get admin_root_path
        expect(response).to redirect_to(new_user_session_path)
        expect(response.body).not_to include('Catches sent late')

        sign_in create(:user)
        get admin_root_path
        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Catches sent late')
      end
    end

    # Catch times (S2F-230): admin-only, shown whatever the catch_local_time flag stage.
    describe 'the catch times section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 9, 12) }

      around { |example| travel_to(now) { example.run } }

      def section = response.parsed_body.at_css('#catch-times')

      def tiles
        section.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      it 'dashboard shows the catch times panel, counts only' do
        angler = create(:user, display_name: 'ZoneName', email: 'zone@example.com')
        2.times { create(:catch, :spotless, user: angler, created_at: now - 1.day, caught_at_zone: 'America/Boise') }
        create(:catch, :spotless, user: angler, created_at: now - 1.day)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section.at_css('.admin-section__title').text.strip).to eq('Catch times')
        expect(tiles).to include('Catches from the form' => '3', 'With a time zone' => '2',
                                 'Share with a time zone' => '67%')
        expect(response.body).not_to include('Boise')
        expect(section.to_html).not_to include(angler.display_name, angler.email)
        expect(section.css('a, table, tr, li')).to be_empty
      end

      # S2F-231
      it 'catch times panel shows form, bite mode and sent late' do
        angler = create(:user)
        zone = 'America/Boise'
        [{}, { logged_via: 'bite_mode', caught_at_zone: zone }, { logged_via: 'bite_mode' },
         { sent_late: true, caught_at_zone: zone }, { sent_late: true, logged_via: 'bite_mode', caught_at_zone: zone },
         { sent_late: true }].each { |attrs| create(:catch, :spotless, user: angler, created_at: now - 1.day, **attrs) }

        get admin_root_path

        expect(tiles).to eq('Catches from the form' => '1', 'With a time zone' => '0', 'Share with a time zone' => '0%',
                            'Bite mode catches' => '2', 'Bite mode with a time zone' => '1',
                            'Catches sent late' => '3', 'Sent late with a time zone' => '2')
        expect(section.at_css('.admin-chart__hint').text).not_to include('Not counted')
        expect(response.body).not_to include('Boise')
      end

      it 'shows the panel, all zeros, with catch_local_time off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:catch_local_time, anything).and_return(false)

        get admin_root_path

        expect(tiles.values).to eq(%w[0 0 0% 0 0 0 0])
      end
    end

    it 'ends the blog views table with a row totalling every page' do
      today = Time.zone.today
      rows = [[BlogPageView::INDEX, today, 'a'], [BlogPageView::INDEX, today, 'b'],
              [BlogPost.published.first.slug, today - 10, 'c'], [BlogPageView::AGENTIC_FLOW, today, 'd']]
      BlogPageView.insert_all(rows.map do |page, on, digest|
        { page:, viewed_on: on, visitor_digest: digest * 64, created_at: Time.current }
      end)

      get admin_root_path

      # 4 counted views, plus the 20 estimated for /agentic-flow before counting.
      cells = response.parsed_body.css('#blog-views tfoot tr').children.map { |cell| cell.text.strip }.compact_blank
      expect(cells).to eq(%w[Total 24 3])
      expect(response.parsed_body.at_css('#blog-views-chart').text).to include('All-time views over time', '24]')
    end

    it 'leaves the blog views chart out before the first view' do
      get admin_root_path

      expect(response.parsed_body.at_css('#blog-views')).to be_present
      expect(response.parsed_body.at_css('#blog-views-chart')).to be_nil
    end

    # Shared catch signups (S2F-164): admin-only, shown whatever the catch_share_link flag stage.
    describe 'the shared catch signups section on the dashboard' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 9, 12) }
      # Signed up long ago, so the admin is not one of the week's signups.
      let(:admin) { create(:user, :admin, created_at: now - 1.year) }

      around { |example| travel_to(now) { example.run } }

      def section
        response.parsed_body.at_css('#catch-share-signups')
      end

      def tiles(node)
        node.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      it 'dashboard shows the shared catch signups panel' do
        active = create(:user, created_at: now - 1.day, signup_source: 'catch_share')
        create(:catch, :spotless, user: active, created_at: now - 1.hour)
        create(:user, created_at: now - 2.days, signup_source: 'catch_share')
        create(:user, created_at: now - 20.days, signup_source: 'catch_share')
        create_list(:user, 2, created_at: now - 3.days)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(section).to be_present
        expect(section.at_css('.admin-section__title').text.strip).to eq('Shared catch signups')
        expect(tiles(section)).to eq(
          'From shared links (last 7 days)' => '2', 'All signups (last 7 days)' => '4',
          'From shared links (total)' => '3', 'Of that total, active' => '1'
        )
        # Rendered right before the blog views panel.
        ids = response.parsed_body.css('section.admin-section').pluck('id')
        expect(ids.index('catch-share-signups')).to eq(ids.index('blog-views') - 1)
      end

      it 'shared catch signups hint says what is and is not counted' do
        get admin_root_path

        expect(section.at_css('.admin-chart__hint').text.squish).to eq(
          'New accounts that came from a shared catch link. Active = logged a catch, saved a spot or posted a bite ' \
          'report. Counting started on December 22, 2026 and includes accounts not yet confirmed. Not counted: ' \
          'anyone who opens the link in one browser and signs up in another (or in the iOS app), and visitors whose ' \
          'browser sends Do Not Track or Global Privacy Control. Excludes test and house accounts.'
        )
      end

      it 'shared catch signups shows zeros' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:catch_share_link, anything).and_return(false)
        create(:user, created_at: now - 1.day)

        get admin_root_path

        expect(response).to have_http_status(:ok)
        expect(tiles(section)).to eq(
          'From shared links (last 7 days)' => '0', 'All signups (last 7 days)' => '1',
          'From shared links (total)' => '0', 'Of that total, active' => '0'
        )
      end

      it 'shared catch signups shows counts only' do
        angler = create(:user, display_name: 'SharedName', email: 'shared@example.com', created_at: now - 1.day,
                               signup_source: 'catch_share')
        fish = create(:fish, name: 'Secretfin Trout')
        create(:catch, :spotless, user: angler, fish: fish, created_at: now - 1.hour)

        get admin_root_path

        expect(tiles(section)['Of that total, active']).to eq('1')
        expect(section.to_html).not_to include(angler.display_name, angler.email, 'Secretfin Trout')
        expect(section.css('a, table, li, img, [href], [src]')).to be_empty
        expect(tiles(section).values).to all(match(/\A\d+\z/))
      end

      # The whole path: the word the shared link stores is the word the panel
      # reads, and what a new account gets by itself (the crew follow) is not activity.
      it 'shared catch signups counts a real signup from a shared link, active once it logs a catch' do
        create(:user, :founder)
        sign_out admin
        get root_path(ref: 'catch_share')
        perform_enqueued_jobs do
          post user_registration_path, params: {
            user: { email: 'linked@example.com', password: 'password', password_confirmation: 'password',
                    agreed_to_terms: '1', birthdate: '1990-01-15' }
          }
        end
        angler = User.find_by!(email: 'linked@example.com')
        expect(angler.following).to be_present
        sign_out :user
        sign_in admin

        get admin_root_path

        expect(tiles(section).values).to eq(%w[1 1 1 0])

        create(:catch, :spotless, user: angler)
        get admin_root_path

        expect(tiles(section).values).to eq(%w[1 1 1 1])
      end

      it 'refuses the dashboard, shared catch signups included, to a member' do
        sign_out admin
        sign_in create(:user)

        get admin_root_path

        expect(response).to redirect_to(root_path)
        expect(response.body).not_to include('Shared catch signups')
      end

      it 'sends a signed-out visitor to sign in without the shared catch signups' do
        sign_out admin

        get admin_root_path

        expect(response).to redirect_to(new_user_session_path)
        expect(response.body).not_to include('Shared catch signups')
      end
    end

    describe 'the engagement page' do
      include ActiveSupport::Testing::TimeHelpers

      it 'the engagement page labels the sign-in snapshot as recent sign-ins' do
        stub_const('ENV', ENV.to_h.merge('FEATURE_LAPSED_ANGLERS_ADMIN' => 'off'))
        create(:user, last_sign_in_at: 2.hours.ago)
        get admin_engagement_path
        snapshot = AdminMetrics.new.active_users_snapshot # after the request: the admin's own visit is tracked

        sections = response.parsed_body.css('.admin-section').index_by do |node|
          node.at_css('.admin-section__title')&.text.to_s.strip
        end
        expect(sections.keys).to include('Recent sign-ins')
        expect(sections.keys).not_to include('Active anglers')
        values = sections['Recent sign-ins'].css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
        expect(values).to eq(snapshot.transform_values(&:to_s))
      end

      it 'the engagement page shows welcome-back card counts only when welcome_back is on' do
        travel_to(Time.zone.local(2026, 12, 9, 12)) do
          seen_at = 5.days.ago
          converted = create(:user, display_name: 'WelcomedAngler', email: 'welcomed@example.com',
                                    welcome_back_seen_at: seen_at)
          create(:catch, :spotless, user: converted, created_at: seen_at + 1.day)
          quiet = create(:user, display_name: 'QuietAngler', email: 'quiet@example.com',
                                welcome_back_seen_at: seen_at)

          get admin_engagement_path

          section = response.parsed_body.at_css('#welcome-back')
          expect(section).to be_present
          expect(section.at_css('.admin-section__title').text.strip).to eq('Welcome-back card')
          expect(section.text.squish).to include('Anglers back after 30+ quiet days who saw the feed card, and how ' \
                                                 'many logged a catch, saved a spot or posted a bite report within ' \
                                                 'a week.')
          tiles = section.css('.admin-metric').to_h do |tile|
            [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
          end
          expect(tiles).to eq('Shown (last 30 days)' => '2', 'Logged within 7 days' => '1', 'Conversion %' => '50.0%')
          # Counts only: no names, emails or links to anglers.
          [converted, quiet].each do |angler|
            expect(section.to_html).not_to include(angler.display_name, angler.email, "/profiles/#{angler.id}")
          end
          expect(section.css('a, table, tr, li')).to be_empty
          # After the sign-in snapshot.
          expect(response.body.index('Recent sign-ins')).to be < response.body.index('id="welcome-back"')

          # Flag off: no section, and its queries never run.
          stub_const('ENV', ENV.to_h.merge('FEATURE_WELCOME_BACK' => 'off'))
          metrics = AdminMetrics.new
          allow(AdminMetrics).to receive(:new).and_return(metrics)
          allow(metrics).to receive(:welcome_back_stats).and_call_original

          get admin_engagement_path

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body.at_css('#welcome-back')).to be_nil
          expect(response.body).not_to include('Welcome-back card', 'Logged within 7 days')
          expect(response.body).to include('Recent sign-ins')
          expect(metrics).not_to have_received(:welcome_back_stats)

          # A non-admin is still redirected.
          stub_const('ENV', ENV.to_h.merge('FEATURE_WELCOME_BACK' => 'on'))
          sign_out admin
          sign_in converted
          get admin_engagement_path

          expect(response).to redirect_to(root_path)
          expect(response.body).not_to include('Welcome-back card')
        end
      end
    end

    describe 'the win-back email card on the engagement page' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 12, 9, 12) }

      around { |example| travel_to(now) { example.run } }

      def winback_card
        response.parsed_body.at_css('#winback-email')
      end

      def card_values
        winback_card.css('.admin-metric').to_h do |tile|
          [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
        end
      end

      def sent(days_ago, **attrs)
        create(:user, winback_email_sent_at: now - days_ago.days, **attrs)
      end

      # Three members sent the recap in the window (one more before it), two
      # came back; no recipient's name or email may show on the card.
      def recipients
        came_back = sent(10, display_name: 'ReturnedAngler', email: 'returned@example.com')
        create(:catch, :spotless, user: came_back, created_at: now - 2.days)
        UserSpot.create!(user: sent(3), spot: create(:spot), created_at: now - 1.day)
        sent(1, display_name: 'QuietAngler', email: 'quiet@example.com')
        sent(40)
        [came_back]
      end

      it 'engagement page shows the win-back card' do
        named = recipients

        get admin_engagement_path

        expect(response).to have_http_status(:ok)
        expect(winback_card).to be_present
        expect(winback_card.at_css('.admin-section__title').text.strip).to eq('Win-back email (last 30 days)')
        expect(card_values).to eq('Sent' => '3', 'Came back' => '2', 'Came back %' => '66.7%')
        html = winback_card.to_html
        expect(html).not_to include('ReturnedAngler', 'QuietAngler', 'returned@example.com', 'quiet@example.com',
                                    "/profiles/#{named.first.id}")
        expect(winback_card.css('a, table, tr, li')).to be_empty
      end

      it 'shows 0% on the win-back card when nothing was sent' do
        get admin_engagement_path

        expect(card_values).to eq('Sent' => '0', 'Came back' => '0', 'Came back %' => '0.0%')
      end

      it 'with winback_email off the engagement page has no win-back card and does not compute it' do
        stub_const('ENV', ENV.to_h.merge('FEATURE_WINBACK_EMAIL' => 'off'))
        recipients
        metrics = AdminMetrics.new
        allow(AdminMetrics).to receive(:new).and_return(metrics)
        allow(metrics).to receive(:winback_stats).and_call_original

        get admin_engagement_path

        expect(response).to have_http_status(:ok)
        expect(winback_card).to be_nil
        expect(response.body).not_to include('Win-back email')
        expect(response.body).to include('Recent sign-ins')
        expect(metrics).not_to have_received(:winback_stats)
      end

      it 'with winback_email set to admins the admin sees the win-back card' do
        stub_const('ENV', ENV.to_h.merge('FEATURE_WINBACK_EMAIL' => 'admins'))

        get admin_engagement_path

        expect(winback_card).to be_present
      end
    end

    describe 'the Skipper daily report on the AI usage page' do
      it 'shows usage against each cap, the alert and failed answers' do
        SkipperDailyReport.create!(day: 1.day.ago.to_date, prompts: 912, signed_in_prompts: 700, guest_prompts: 212,
                                   members_at_cap: 41, guests_at_cap: 17, answer_errors: 6,
                                   peak_global_prompts: 930, cap_alerted_at: 1.day.ago, finalized_at: Time.current)
        SkipperDailyReport.create!(day: Time.current.utc.to_date, peak_global_prompts: 15)

        get admin_ai_usage_path

        expect(response.body).to include('Daily report', '930 (93.0%)', 'alerted', '(so far)')
        expect(response.body).to match(%r{<td>912</td>\s*<td>700</td>\s*<td>212</td>\s*<td>41</td>\s*<td>17</td>})
        expect(response.body).to include('reaches 800 (80%)')
      end

      it 'says there is no report yet on a new install' do
        get admin_ai_usage_path

        expect(response.body).to include('No daily report yet')
      end
    end

    describe 'POST /admin/email_prospects' do
      it 'creates a valid prospect' do
        expect do
          post admin_email_prospects_path, params: { email_prospect: { email: 'lead@example.com' } }
        end.to change(EmailProspect, :count).by(1)

        expect(response).to redirect_to(admin_email_prospects_path)
      end

      it 'rejects an invalid prospect' do
        expect do
          post admin_email_prospects_path, params: { email_prospect: { email: '' } }
        end.not_to change(EmailProspect, :count)

        expect(response).to redirect_to(admin_email_prospects_path)
      end
    end

    describe 'POST /admin/invoke_welcome_email' do
      it 'triggers the welcome mailer for the signed-in admin' do
        mailer = double(deliver_now: true)
        allow(WelcomeEmailer).to receive(:send_welcome_email).with(admin.id).and_return(mailer)

        post admin_invoke_welcome_email_path, params: { welcome_email: 'true' }

        expect(WelcomeEmailer).to have_received(:send_welcome_email).with(admin.id)
        expect(response).to redirect_to(admin_root_path)
      end
    end

    describe 'moderation' do
      it 'renders the reports queue' do
        create(:report, reportable: create(:post))
        get admin_reports_path
        expect(response).to have_http_status(:ok)
      end

      it 'allows content by dismissing its pending reports' do
        post = create(:post)
        report = create(:report, reportable: post)

        post allow_admin_reports_path,
             params: { reportable_type: 'Post', reportable_id: post.id }

        expect(report.reload).to be_dismissed
        expect(Post.not_under_review).to include(post)
        expect(response).to redirect_to(admin_reports_path)
      end

      it 'deletes reported content' do
        reported = create(:post)
        create(:report, reportable: reported)

        expect do
          post remove_admin_reports_path,
               params: { reportable_type: 'Post', reportable_id: reported.id }
        end.to change(Post, :count).by(-1)

        expect(response).to redirect_to(admin_reports_path)
      end

      it 'allows a reported spot by dismissing its pending reports' do
        spot = create(:spot)
        report = create(:report, reportable: spot)

        post allow_admin_reports_path,
             params: { reportable_type: 'Spot', reportable_id: spot.id }

        expect(report.reload).to be_dismissed
        expect(Spot.not_under_review).to include(spot)
      end

      it 'deletes a reported spot' do
        spot = create(:spot)
        create(:report, reportable: spot)

        expect do
          post remove_admin_reports_path,
               params: { reportable_type: 'Spot', reportable_id: spot.id }
        end.to change(Spot, :count).by(-1)
      end

      it 'the reports queue lists, allows and deletes a reported bite report' do
        author = create(:user, display_name: 'Bite Reporter')
        bite = create(:spot_report, user: author, bite: :hot, note: 'Perch <b>stacked</b> on the drop-off',
                                    ice_thickness_in: 6.5)
        report = create(:report, reportable: bite)

        get admin_reports_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('SpotReport', 'Bite Reporter',
                                         'Hot — Perch &lt;b&gt;stacked&lt;/b&gt; on the drop-off — Ice 6.5 in')
        expect(response.body).to include(%(name="reportable_type" value="SpotReport"))

        post allow_admin_reports_path, params: { reportable_type: 'SpotReport', reportable_id: bite.id }
        expect(report.reload).to be_dismissed
        expect(SpotReport.not_under_review).to include(bite)
        expect(response).to redirect_to(admin_reports_path)

        create(:report, reportable: bite)
        expect do
          post remove_admin_reports_path, params: { reportable_type: 'SpotReport', reportable_id: bite.id }
        end.to change(SpotReport, :count).by(-1)
        expect(Report.where(reportable_type: 'SpotReport', reportable_id: bite.id)).to be_empty
        expect(response).to redirect_to(admin_reports_path)
      end

      it 'renders the queue with reported catches and comments without erroring' do
        create(:report, reportable: create(:catch))
        create(:report, reportable: create(:comment))

        get admin_reports_path
        expect(response).to have_http_status(:ok)
      end

      it 'allows a reported catch by dismissing its pending reports' do
        landed = create(:catch)
        report = create(:report, reportable: landed)

        post allow_admin_reports_path,
             params: { reportable_type: 'Catch', reportable_id: landed.id }

        expect(report.reload).to be_dismissed
        expect(Catch.not_under_review).to include(landed)
      end

      it 'deletes a reported catch' do
        landed = create(:catch)
        create(:report, reportable: landed)

        expect do
          post remove_admin_reports_path,
               params: { reportable_type: 'Catch', reportable_id: landed.id }
        end.to change(Catch, :count).by(-1)
      end

      it 'allows a reported comment by dismissing its pending reports' do
        comment = create(:comment)
        report = create(:report, reportable: comment)

        post allow_admin_reports_path,
             params: { reportable_type: 'Comment', reportable_id: comment.id }

        expect(report.reload).to be_dismissed
        expect(Comment.not_under_review).to include(comment)
      end

      it 'deletes a reported comment' do
        comment = create(:comment)
        create(:report, reportable: comment)

        expect do
          post remove_admin_reports_path,
               params: { reportable_type: 'Comment', reportable_id: comment.id }
        end.to change(Comment, :count).by(-1)
      end

      # A trophy-holding catch whose photo was flagged: the record passes to the
      # runner-up for the length of the review, and the admin's decision settles it.
      context 'when a reported catch held a trophy' do
        let(:fish) { create(:fish, name: 'Reviewfish') }
        let!(:winner) { create(:catch, :public, :with_photo, fish: fish, length: 40.0, weight: nil) }
        let!(:runner_up) { create(:catch, :public, :with_photo, fish: fish, length: 30.0, weight: nil) }

        def holder
          Trophy.find_by(fish: fish, category: :length)&.catch
        end

        before do
          create(:report, reportable: winner)
          expect(holder).to eq(runner_up)
        end

        it 'gives the trophy back to the catch when the admin allows it' do
          post allow_admin_reports_path, params: { reportable_type: 'Catch', reportable_id: winner.id }

          expect(holder).to eq(winner)
          expect(Trophy.visible.where(fish: fish).map(&:catch)).to eq([winner])
        end

        it 'shows the restored record in the Trophy Case' do
          post allow_admin_reports_path, params: { reportable_type: 'Catch', reportable_id: winner.id }
          get trophies_path

          expect(response.body).to include('Reviewfish', '40')
        end

        it 'leaves the trophy with the runner-up when the admin deletes the catch' do
          post remove_admin_reports_path, params: { reportable_type: 'Catch', reportable_id: winner.id }

          expect(holder).to eq(runner_up)
        end
      end

      context 'when removing a reported trophy' do
        let(:fish) { create(:fish) }
        let(:angler) { create(:user) }
        let!(:winner) { create(:catch, :public, :with_photo, user: angler, fish: fish, length: 40.0, weight: nil) }
        let(:trophy) { Trophy.find_by!(fish: fish, category: :length) }

        def remove_trophy
          create(:report, reportable: trophy)
          post remove_admin_reports_path, params: { reportable_type: 'Trophy', reportable_id: trophy.id }
        end

        it 'does not come back when another catch of that species is saved' do
          remove_trophy
          create(:catch, fish: fish, length: nil, weight: nil) # any save re-runs the awarder

          expect(Trophy.where(fish: fish, category: :length)).to be_empty
        end

        it 'does not come back when the angler edits the removed catch' do
          remove_trophy
          winner.reload.update!(notes: 'edited after removal')

          expect(Trophy.where(catch_id: winner.id)).to be_empty
        end

        it 'keeps the catch in the angler logbook and clears the pending report' do
          remove_trophy

          expect(Catch.exists?(winner.id)).to be(true)
          expect(winner.reload.trophy_revoked_at).to be_present
          expect(Report.pending.where(reportable_type: 'Trophy')).to be_empty
        end

        it 'passes the record to the next eligible catch as a fresh trophy' do
          runner_up = create(:catch, :public, :with_photo, fish: fish, length: 30.0, weight: nil)
          removed_id = trophy.id
          remove_trophy

          successor = Trophy.find_by!(fish: fish, category: :length)
          expect(successor.catch).to eq(runner_up)
          expect(successor.id).not_to eq(removed_id)
          expect(successor).not_to be_under_review
        end
      end

      it 'rejects an unknown reportable type' do
        post allow_admin_reports_path,
             params: { reportable_type: 'User', reportable_id: create(:user).id }

        expect(response).to redirect_to(spots_path)
      end
    end
  end
end
