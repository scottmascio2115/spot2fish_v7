# frozen_string_literal: true

require 'rails_helper'

# Admin::DashboardController#send_welcome_email (POST /admin/invoke_welcome_email)
# after S2F-013: the previews are a table, the win-back recap is behind the
# winback_email flag and goes out with deliver_later, the others still go out
# inline. Subjects, bodies and the dashboard button are covered in
# spec/requests/admin_preview_emails_spec.rb; this file pins the delivery mode,
# the recipient and the audience state for each branch of the action.
#
# GET /admin after S2F-092: a bite report counts as activity in the Active &
# lapsed anglers section, and the Bite reports section shows the feature's
# own counts (counts only, whatever the spot_bite_reports flag stage).
RSpec.describe 'Admin::Dashboard', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 9, 12) }
  let(:admin) { create(:user, :admin, email: 'skipper-admin@example.com') }
  let(:deliveries) { ActionMailer::Base.deliveries }

  around { |example| travel_to(now) { example.run } }

  before { deliveries.clear }

  describe 'POST /admin/invoke_welcome_email' do
    context 'with the win-back preview as an admin' do
      before { sign_in admin }

      it 'enqueues one recap for the admin, delivers it later, and leaves winback_email_sent_at as it was' do
        earlier = now - 45.days
        admin.update!(winback_email_sent_at: earlier)
        member = create(:user, email: 'member@example.com')

        expect { post admin_invoke_welcome_email_path, params: { winback: '1' } }
          .to have_enqueued_mail(WinbackMailer, :recap).with(admin.id).exactly(:once)
        expect(response).to redirect_to(admin_root_path)
        expect(flash[:notice]).to eq('Email sent to your account.')
        expect(deliveries).to be_empty

        perform_enqueued_jobs

        expect(deliveries.map(&:to)).to eq([['skipper-admin@example.com']])
        expect(admin.reload.winback_email_sent_at).to eq(earlier)
        expect(member.reload.winback_email_sent_at).to be_nil
      end

      it 'sends nothing while the winback_email flag is off' do
        stub_const('ENV', ENV.to_h.merge('FEATURE_WINBACK_EMAIL' => 'off'))

        expect { post admin_invoke_welcome_email_path, params: { winback: '1' } }
          .not_to have_enqueued_mail(WinbackMailer, :recap)
        perform_enqueued_jobs

        expect(response).to redirect_to(admin_root_path)
        expect(deliveries).to be_empty
        expect(admin.reload.winback_email_sent_at).to be_nil
      end
    end

    it 'redirects a non-admin away and sends them no win-back recap' do
      member = create(:user)
      sign_in member

      expect { post admin_invoke_welcome_email_path, params: { winback: '1' } }
        .not_to have_enqueued_mail(WinbackMailer, :recap)
      perform_enqueued_jobs

      expect(response).to redirect_to(root_path)
      expect(deliveries).to be_empty
      expect(member.reload.winback_email_sent_at).to be_nil
    end

    context 'with the existing previews as an admin' do
      before { sign_in admin }

      %i[welcome_email ai_email announcement ios_announcement].each do |param|
        it "still delivers the #{param} preview to the admin inside the request" do
          post admin_invoke_welcome_email_path, params: { param => '1' }

          expect(response).to redirect_to(admin_root_path)
          expect(deliveries.map(&:to)).to eq([['skipper-admin@example.com']])
          expect(enqueued_jobs).to be_empty
        end
      end
    end
  end

  describe 'GET /admin' do
    def section(id)
      response.parsed_body.at_css("##{id}")
    end

    def tiles(node)
      node.css('.admin-metric').to_h do |tile|
        [tile.at_css('.admin-metric__label').text.strip, tile.at_css('.admin-metric__value').text.strip]
      end
    end

    # On someone else's public spot, so the report brings no save with it.
    def post_bite_report(user, at:, ice: nil, spot: create(:spot, :public))
      create(:spot_report, user: user, spot: spot, created_at: at, ice_thickness_in: ice)
    end

    context 'as an admin' do
      before { sign_in admin }

      it 'the active anglers hint names bite reports' do
        reporter = create(:user)
        post_bite_report(reporter, at: now - 1.day)

        get admin_root_path

        winback = section('winback')
        expect(winback.at_css('.admin-chart__hint').text.squish).to eq(
          'Active = logged a catch, saved a spot or posted a bite report. Excludes test and house accounts.'
        )
        expect(tiles(winback)['Active (<30 days)']).to eq('1')
      end

      it 'shows the Bite reports counts' do
        first = create(:user, display_name: 'BiteReporterName', email: 'reporter@example.com')
        second = create(:user)
        spot = create(:spot, :public, name: 'Hidden Honey Hole', lat: 28.123456, long: -81.654321)
        reported = post_bite_report(first, at: now - 1.hour, ice: 5.5, spot: spot)
        reported.update!(note: 'Hit them on a jig by the dock')
        post_bite_report(first, at: now - 2.days)
        post_bite_report(second, at: now - 3.days, ice: 2)
        post_bite_report(second, at: now - 8.days)
        post_bite_report(create(:user, :smoke_test), at: now - 1.hour)
        create(:report, reportable: reported, user: create(:user))

        get admin_root_path

        expect(response).to have_http_status(:ok)
        bite_reports = section('bite-reports')
        expect(bite_reports.at_css('.admin-section__title').text.strip).to eq('Bite reports')
        expect(bite_reports.at_css('.admin-chart__hint').text.squish).to eq(
          'Bite reports posted on spots in the last 7 days. Excludes test and house accounts.'
        )
        expect(tiles(bite_reports)).to eq(
          'Bite reports' => '3', 'Anglers who posted one' => '2', 'With ice thickness' => '2', 'Under review' => '1'
        )
        chart = bite_reports.at_css('.admin-chart')
        expect(chart.at_css('.admin-chart__title').text.strip).to eq('Bite reports per week')
        expect(chart.to_html).to include('Chartkick')
        # Counts only: no names, notes, spots or links.
        html = bite_reports.to_html
        expect(html).not_to include(first.display_name, first.email, "/profiles/#{first.id}", reported.note,
                                    spot.name, '28.12', '-81.65', "/spots/#{spot.id}")
        expect(bite_reports.css('a, table, tr, li')).to be_empty
        # Rendered after the What works here panel.
        ids = response.parsed_body.css('section.admin-section').pluck('id')
        expect(ids.index('bite-reports')).to be > ids.index('spot-patterns')
      end

      it 'shows the Bite reports section with zeros while spot_bite_reports is off' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:spot_bite_reports, anything).and_return(false)

        get admin_root_path

        expect(tiles(section('bite-reports'))).to eq(
          'Bite reports' => '0', 'Anglers who posted one' => '0', 'With ice thickness' => '0', 'Under review' => '0'
        )
      end

      it 'runs the same number of queries with 1 and with 20 bite reports' do
        query_count = lambda do
          queries = 0
          counter = lambda do |*, payload|
            queries += 1 unless %w[SCHEMA TRANSACTION CACHE].include?(payload[:name]) || payload[:cached]
          end
          ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { get admin_root_path }
          queries
        end
        add_reports = lambda do |count|
          count.times do |i|
            report = post_bite_report(create(:user), at: now - (i % 10).days, ice: i.even? ? 3 : nil)
            create(:report, reportable: report, user: create(:user)) if (i % 3).zero?
          end
        end

        add_reports.call(1)
        with_one = query_count.call
        add_reports.call(19)

        expect(SpotReport.count).to eq(20)
        expect(query_count.call).to eq(with_one)
      end
    end

    # Scott, 2026-12-29: a score from A to F for each blog post on the admin page.
    context 'with the blog post grades' do
      let(:panel) { response.parsed_body.at_css('#blog-grades') }

      before { sign_in admin }

      it 'shows a letter for every category of each graded post, and what would raise it' do
        get admin_root_path

        graded = BlogGrade.for_all_posts.find(&:graded?)
        row = panel.css('tbody tr').find { |tr| tr.at_css('th').text.include?(graded.post.title) }
        expect(panel.css('thead th').map(&:text))
          .to eq(['Post', 'Overall', 'First impression', 'Teaching', 'Storytelling', 'Writing', 'Professionalism',
                  'Hireability', 'Impress', 'Proof', 'Easy to read'])
        expect(row.css('td').map { |td| td.text.strip })
          .to eq([graded, *graded.categories].map { |part| "#{part.letter}\u00A0#{part.score.floor}" })
        expect(panel.text).to include(graded.categories.flat_map(&:to_improve).first.fix)
        expect(panel.css('tbody tr').size).to eq(BlogPost.all.size)
      end

      it 'says so when a post has no grade for its current text' do
        allow(BlogGrade).to receive(:answers).and_return({})

        get admin_root_path

        expect(panel.css('tbody tr').map { |tr| tr.at_css('td').text }).to all(include('Not graded yet'))
        expect(panel.css('.m3-chip')).to be_empty
      end
    end

    it 'a member is refused /admin' do
      post_bite_report(create(:user), at: now - 1.day)
      sign_in create(:user)

      get admin_root_path

      expect(response).to redirect_to(root_path)
      expect(response.body).not_to include('Bite reports')
    end
  end
end
