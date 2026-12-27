# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BlogPageView do
  let(:browser) { 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Safari/604.1' }
  let(:day) { Date.new(2026, 12, 21) }

  describe '.record' do
    it 'counts a visitor once a day per page' do
      expect(described_class.record(page: 'a-post', ip: '203.0.113.5', user_agent: browser, on: day)).to eq(1)
      expect(described_class.record(page: 'a-post', ip: '203.0.113.5', user_agent: browser, on: day)).to eq(0)
      described_class.record(page: BlogPageView::INDEX, ip: '203.0.113.5', user_agent: browser, on: day)
      described_class.record(page: 'a-post', ip: '203.0.113.5', user_agent: browser, on: day + 1)
      described_class.record(page: 'a-post', ip: '198.51.100.7', user_agent: browser, on: day)

      expect(described_class.totals).to include('a-post' => 3, BlogPageView::INDEX => 1)
    end

    it 'stores no IP address or browser string, and a different code each day' do
      described_class.record(page: 'a-post', ip: '203.0.113.5', user_agent: browser, on: day)
      described_class.record(page: 'a-post', ip: '203.0.113.5', user_agent: browser, on: day + 1)

      digests = described_class.pluck(:visitor_digest)
      expect(digests.uniq.size).to eq(2)
      expect(digests).to all(match(/\A\h{64}\z/))
      expect(described_class.all.map(&:attributes).to_s).not_to include('203.0.113.5', 'iPhone')
    end
  end

  # Scott, 2026-12-27: 20 stand in for /agentic-flow's visits from Dec 12, when it
  # went live, to Dec 24, when counting started.
  describe 'the visits before counting started' do
    it 'adds the estimate once, on top of the real count, and stores nothing' do
      flow = BlogPageView::AGENTIC_FLOW
      expect(described_class.totals).to eq(flow => 20)
      expect(described_class.total(flow)).to eq(20)

      %w[203.0.113.5 198.51.100.7].each { |ip| described_class.record(page: flow, ip:, user_agent: browser, on: day) }
      expect(described_class.totals).to eq(flow => 22)
      expect(described_class.total(flow)).to eq(22)
      expect(described_class.count).to eq(2)
    end

    it 'gives no other page an estimate' do
      described_class.record(page: 'a-post', ip: '203.0.113.5', user_agent: browser, on: day)
      expect(described_class.total('a-post')).to eq(1)
      expect(described_class.total(BlogPageView::INDEX)).to eq(0)
    end
  end

  describe '.bot?' do
    it 'flags crawlers, scripts and empty agents but not browsers' do
      expect(described_class.bot?(browser)).to be(false)
      googlebot = 'Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)'
      expect(described_class.bot?(googlebot)).to be(true)
      expect(described_class.bot?('LinkedInBot/1.0 (compatible; Mozilla/5.0)')).to be(true)
      expect(described_class.bot?('curl/8.5.0')).to be(true)
      expect(described_class.bot?('Mozilla/5.0 HeadlessChrome/131.0')).to be(true)
      expect(described_class.bot?('')).to be(true)
      expect(described_class.bot?(nil)).to be(true)
    end
  end

  describe '.public_count' do
    it 'is the total from the threshold up, nil below it' do
      expect(described_class.public_count(nil)).to be_nil
      expect(described_class.public_count(BlogPageView::PUBLIC_THRESHOLD - 1)).to be_nil
      expect(described_class.public_count(BlogPageView::PUBLIC_THRESHOLD)).to eq(100)
    end
  end
end
