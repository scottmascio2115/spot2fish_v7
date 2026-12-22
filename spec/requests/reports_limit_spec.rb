# frozen_string_literal: true

require 'rails_helper'

# A report hides its target immediately and, after a few items, suspends the
# author's posting. Filing them is therefore capped per account and per IP.
RSpec.describe 'Report limits', type: :request do
  let(:user) { create(:user) }
  let(:limit) { ReportsController::DAILY_REPORT_LIMIT }

  before { sign_in user }

  def report(target, **)
    post(reports_path, params: { reportable_type: target.class.name, reportable_id: target.id }, **)
  end

  def fill_daily_limit
    limit.times { create(:report, user: user, reportable: create(:post)) }
  end

  describe 'per account, per day' do
    it 'files reports up to the limit' do
      (limit - 1).times { create(:report, user: user, reportable: create(:post)) }
      target = create(:post)

      expect { report(target) }.to change(Report, :count).by(1)
      expect(target).to be_under_review
    end

    it 'refuses the next one: nothing is hidden and the author is not told' do
      fill_daily_limit
      target = create(:post)

      expect { report(target) }.not_to change(Report, :count)
      expect(target).not_to be_under_review
      expect(ReportNotificationJob).not_to have_been_enqueued
      expect(response).to redirect_to(feed_path)
      expect(flash[:alert]).to include('reported a lot of content today')
    end

    it 'answers a Turbo Stream request with 429 and leaves the card on the page' do
      fill_daily_limit
      target = create(:post)

      report(target, headers: { 'Accept' => 'text/vnd.turbo-stream.html' })

      expect(response).to have_http_status(:too_many_requests)
      expect(response.body).to include('reported a lot of content today')
      expect(response.body).not_to include(%(action="remove"))
    end

    it 'cannot be used to suspend another angler once the limit is reached' do
      fill_daily_limit
      author = create(:user)
      create_list(:post, User::POSTING_SUSPENSION_THRESHOLD, user: author).each { |item| report(item) }

      expect(author.reload).not_to be_posting_suspended
    end

    it 'does not count reports older than a day' do
      fill_daily_limit
      Report.where(user: user).update_all(created_at: 25.hours.ago)

      expect { report(create(:post)) }.to change(Report, :count).by(1)
    end

    it 'still answers normally when the angler re-reports something already reported' do
      fill_daily_limit
      already = Report.where(user: user).first.reportable

      expect { report(already) }.not_to change(Report, :count)
      expect(flash[:notice]).to include('reported for review')
    end

    it "does not count other anglers' reports" do
      other = create(:user)
      limit.times { create(:report, user: other, reportable: create(:post)) }

      expect { report(create(:post)) }.to change(Report, :count).by(1)
    end

    it 'does not limit an admin' do
      user.update!(admin: true)
      fill_daily_limit

      expect { report(create(:post)) }.to change(Report, :count).by(1)
    end
  end

  it 'stores at most 500 characters of the reason' do
    target = create(:post)

    post reports_path, params: { reportable_type: 'Post', reportable_id: target.id, reason: 'x' * 5_000 }

    expect(Report.last.reason.length).to eq(ReportsController::MAX_REASON_LENGTH)
  end

  describe 'per IP' do
    around do |example|
      original = Rack::Attack.cache.store
      Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
      example.run
      Rack::Attack.cache.store = original
    end

    it 'throttles the 31st report request in an hour from one address, whatever the path spelling' do
      target = create(:post)
      30.times do |i|
        post "#{reports_path}#{['', '.html', '/'][i % 3]}",
             params: { reportable_type: 'Post', reportable_id: target.id }
        expect(response).not_to have_http_status(:too_many_requests)
      end

      expect { report(create(:post)) }.not_to change(Report, :count)
      expect(response).to have_http_status(:too_many_requests)
      expect(request.env['rack.attack.matched']).to eq('reports/ip')
    end
  end
end
