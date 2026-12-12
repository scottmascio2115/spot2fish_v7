# frozen_string_literal: true

require 'rails_helper'

# The cost-guard report: Skipper usage against each cap, per UTC day, and the
# alert at 80% of the global daily cap. It reads the caps; it must never
# change one.
RSpec.describe SkipperDailyReport, :sentry_capture do
  include ActiveSupport::Testing::TimeHelpers

  let(:day) { Date.new(2026, 12, 9) }
  let(:noon) { Time.utc(2026, 12, 9, 12) }

  def prompts(count, at:, ip_prefix: '10.9', user_id: nil)
    rows = Array.new(count) do |i|
      { ip: user_id ? '198.51.100.9' : "#{ip_prefix}.#{i / 250}.#{i % 250}", user_id: user_id,
        path: '/ai/fishing_guide', request_method: 'POST', timestamp: at, created_at: at, updated_at: at }
    end
    ThrottleLog.insert_all(rows) # rubocop:disable Rails/SkipsModelValidations
  end

  describe 'the caps it reports against' do
    it 'are the ones AiController enforces, unchanged' do
      expect([AiController::GLOBAL_DAILY_PROMPT_LIMIT, AiController::USER_PROMPT_LIMIT,
              AiController::GUEST_PROMPT_LIMIT]).to eq([1_000, 10, 3])
      expect(described_class.global_limit).to eq(AiController::GLOBAL_DAILY_PROMPT_LIMIT)
      expect(described_class.alert_threshold).to eq(800)
    end
  end

  describe '.finalize!' do
    let(:member) { create(:user) }
    let(:capped_member) { create(:user) }

    before do
      prompts(4, at: noon, user_id: member.id)
      prompts(AiController::USER_PROMPT_LIMIT, at: noon, user_id: capped_member.id)
      # Three guest prompts from three different addresses: nobody at the cap.
      prompts(AiController::GUEST_PROMPT_LIMIT, at: noon)
      create_list(:throttle_log, AiController::GUEST_PROMPT_LIMIT, ip: '203.0.113.5', timestamp: noon)
      create_list(:throttle_log, AiController::GUEST_PROMPT_LIMIT, ip: '203.0.113.6', timestamp: noon)
      create(:throttle_log, ip: '203.0.113.7', timestamp: noon)
      # The days either side must not be counted.
      create(:throttle_log, timestamp: Time.utc(2026, 12, 8, 11, 0))
      create(:throttle_log, timestamp: Time.utc(2026, 12, 10, 0, 0, 1))
    end

    it 'counts the day\'s prompts against each cap' do
      report = described_class.finalize!(day)

      expect(report).to have_attributes(
        day: day, prompts: 24, signed_in_prompts: 14, guest_prompts: 10,
        members_at_cap: 1, guests_at_cap: 2, finalized_at: be_present
      )
    end

    it 'reports yesterday by default' do
      travel_to(Time.utc(2026, 12, 10, 0, 20)) { expect(described_class.finalize!.day).to eq(day) }
    end

    it 'keeps what was counted during the day' do
      described_class.record_answer_error(now: noon)
      travel_to(noon) { described_class.observe! }

      report = described_class.finalize!(day)

      expect(report).to have_attributes(answer_errors: 1, peak_global_prompts: 24)
    end

    it 'is safe to run twice' do
      described_class.finalize!(day)

      expect { described_class.finalize!(day) }.not_to change(described_class, :count)
      expect(described_class.find_by(day: day).prompts).to eq(24)
    end

    it 'writes one summary line to the log, with counts only' do
      allow(Rails.logger).to receive(:info)

      described_class.finalize!(day)

      expect(Rails.logger).to have_received(:info).with(
        '[skipper-report] day=2026-12-09 prompts=24 signed_in=14 guest=10 members_at_cap=1 guests_at_cap=2 ' \
        'answer_errors=0 peak_24h=0/1000'
      )
    end

    it 'stores no address, user id or prompt' do
      report = described_class.finalize!(day)

      expect(report.attributes.to_s).not_to match(/203\.0\.113|198\.51\.100/)
      expect(described_class.column_names)
        .to match_array(%w[id day prompts signed_in_prompts guest_prompts members_at_cap guests_at_cap answer_errors
                           peak_global_prompts cap_alerted_at finalized_at created_at updated_at])
    end

    it 'drops reports older than the retention window' do
      old = described_class.create!(day: day - described_class::KEEP_FOR - 1.day)
      kept = described_class.create!(day: day - 30)

      described_class.finalize!(day)

      expect(described_class.where(id: [old.id, kept.id]).ids).to eq([kept.id])
    end
  end

  describe '.observe!' do
    around { |example| travel_to(noon) { example.run } }

    it 'remembers the highest rolling 24 hours seen that day' do
      prompts(120, at: 2.hours.ago)
      described_class.observe!
      ThrottleLog.limit(100).delete_all

      expect(described_class.observe!.peak_global_prompts).to eq(120)
    end

    it 'says nothing below 80% of the global cap' do
      prompts(799, at: 2.hours.ago)

      report = described_class.observe!

      expect(report.cap_alerted_at).to be_nil
      expect(sentry_events).to be_empty
    end

    it 'alerts through Sentry when usage reaches 80% of the global cap' do
      prompts(800, at: 2.hours.ago)

      report = described_class.observe!

      event = sent(sentry_error_events.sole)
      expect(event).to include('message' => 'Skipper usage has reached 80% of the global daily cap',
                               'level' => 'warning')
      expect(event['tags']).to include('alert' => 'skipper_global_cap')
      expect(event['extra']).to eq('prompts_last_24h' => 800, 'global_daily_cap' => 1_000, 'alert_at' => 800)
      expect(report.cap_alerted_at).to be_present
    end

    it 'alerts once a day, not on every check' do
      prompts(900, at: 2.hours.ago)

      3.times { described_class.observe! }

      expect(sentry_error_events.size).to eq(1)
    end

    it 'alerts again the next day if usage is still that high' do
      prompts(900, at: 1.hour.ago)
      described_class.observe!
      travel_to(noon + 13.hours)
      described_class.observe!

      expect(sentry_error_events.size).to eq(2)
    end

    it 'only counts the rolling 24 hours the cap is measured against' do
      prompts(900, at: 25.hours.ago)

      expect(described_class.observe!.peak_global_prompts).to eq(0)
      expect(sentry_events).to be_empty
    end

    it 'sends counts only' do
      prompts(850, at: 2.hours.ago)

      described_class.observe!

      expect(everything_sent).not_to match(/10\.9\.\d+\.\d+|fishing_guide/)
    end
  end

  describe '.record_answer_error' do
    it 'counts against the UTC day it happened on' do
      2.times { described_class.record_answer_error(now: noon) }
      described_class.record_answer_error(now: noon + 1.day)

      expect(described_class.find_by(day: day).answer_errors).to eq(2)
      expect(described_class.find_by(day: day + 1).answer_errors).to eq(1)
    end

    it 'never raises into the request that is already handling a failure' do
      allow(described_class).to receive(:for_day).and_raise(ActiveRecord::ConnectionNotEstablished)

      expect(described_class.record_answer_error).to be_nil
    end
  end
end
