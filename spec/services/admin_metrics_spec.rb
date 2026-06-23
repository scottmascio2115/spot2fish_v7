# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AdminMetrics do
  subject(:metrics) { described_class.new }

  describe '#activation_funnel' do
    it 'counts distinct users reaching each stage with conversion percentages' do
      # A user who saved a spot, used Skipper, and posted.
      power_user = create(:user)
      power_user.spots << create(:spot)
      chat = create(:chat, user: power_user)
      create(:message, chat: chat, role: 'user')
      create(:post, user: power_user)

      # A user who only signed up.
      create(:user)

      funnel = metrics.activation_funnel.to_h { |label, count, pct| [label, [count, pct]] }

      expect(funnel['Signed up'][0]).to eq(2)
      expect(funnel['Saved a spot'][0]).to eq(1)
      expect(funnel['Used Skipper'][0]).to eq(1)
      expect(funnel['Posted'][0]).to eq(1)
      expect(funnel['Saved a spot'][1]).to eq(50.0)
    end
  end

  describe '#suspended_users' do
    it 'returns users at or over the posting-suspension threshold via one query path' do
      threshold = User::POSTING_SUSPENSION_THRESHOLD
      offender = create(:user)

      threshold.times do
        post = create(:post, user: offender)
        create(:report, reportable: post)
      end

      # A user with a single flagged item stays under the threshold.
      clean = create(:user)
      create(:report, reportable: create(:post, user: clean))

      result = metrics.suspended_users

      expect(result.map(&:first)).to include(offender)
      expect(result.map(&:first)).not_to include(clean)
      expect(result.find { |user, _| user == offender }.last).to eq(threshold)
    end
  end

  describe '#new_users_per_day' do
    it 'returns a date-keyed series covering the window' do
      create(:user)
      series = metrics.new_users_per_day

      expect(series).to be_a(Hash)
      expect(series.values.sum).to be >= 1
      expect(series.keys).to all(be_a(Date))
    end
  end

  describe '#global_cap_pct' do
    it 'reports recent prompts as a percentage of the global daily cap' do
      create(:throttle_log, timestamp: 1.hour.ago)
      expected = (1.0 / AiController::GLOBAL_DAILY_PROMPT_LIMIT * 100).round(1)

      expect(metrics.global_cap_pct).to eq(expected)
    end
  end
end
