# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BiteModeSession do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:spot) { create(:spot, users: [user]) }
  let(:bass) { create(:fish, name: 'Session Bass') }
  let(:gill) { create(:fish, name: 'Session Gill') }
  let(:start) { Time.zone.local(2026, 6, 1, 6, 0, 0) }

  around { |example| travel_to(start) { example.run } }

  def log(fish, created_at: Time.current, **attrs)
    create(:catch, user: user, spot: spot, fish: fish, created_at: created_at, **attrs)
  end

  describe '#tally' do
    it 'tally counts only the user\'s catches at the spot since the session start' do
      log(bass, created_at: 1.minute.ago) # before the session
      log(bass)
      log(bass)
      log(gill)
      create(:catch, user: user, fish: bass, spot: create(:spot, users: [user])) # another spot
      create(:catch, fish: bass, spot: spot)                                     # another angler

      expect(described_class.new(user, spot, start).tally).to eq([['Session Bass', 2], ['Session Gill', 1]])
    end

    it 'orders by count, then by name' do
      log(gill)
      log(bass)

      expect(described_class.new(user, spot, start).tally).to eq([['Session Bass', 1], ['Session Gill', 1]])
    end

    it 'counts a catch made exactly at the start' do
      log(bass, created_at: start)

      expect(described_class.new(user, spot, start).tally).to eq([['Session Bass', 1]])
    end
  end

  describe '#summary' do
    it 'is "No fish yet this session" when nothing was logged' do
      expect(described_class.new(user, spot, start).summary).to eq('No fish yet this session')
    end

    it 'joins the counts, without pluralising species names' do
      2.times { log(bass) }
      log(gill)

      expect(described_class.new(user, spot, start).summary).to eq('2 Session Bass, 1 Session Gill this session')
    end
  end

  describe '#last_bait' do
    # S2F-041: the S2F-039 times (1-3 days back) encoded the stale-bait bug;
    # they now sit inside the 12-hour window.
    it 'last_bait picks the newest bait from the last 12 hours' do
      log(bass, caught_at: 11.hours.ago, bait_used: 'Old worm', created_at: start - 11.hours)
      log(bass, caught_at: 3.hours.ago, bait_used: 'Chatterbait', created_at: start - 3.hours)
      log(bass, caught_at: 1.hour.ago, bait_used: nil)
      log(bass, caught_at: 30.minutes.ago, bait_used: '')
      create(:catch, user: user, fish: bass, spot: create(:spot, users: [user]), caught_at: 1.minute.ago,
                     bait_used: 'Elsewhere jig')
      create(:catch, fish: bass, spot: spot, caught_at: 1.minute.ago, bait_used: 'Stranger spoon')

      expect(described_class.new(user, spot, start).last_bait).to eq('Chatterbait')
    end

    it 'last_bait ignores a bait caught more than 12 hours ago' do
      log(bass, caught_at: 45.days.ago, created_at: 45.days.ago, bait_used: 'Crankbait')
      log(bass, caught_at: 12.hours.ago - 1.second, created_at: 12.hours.ago - 1.second, bait_used: 'Jig')

      expect(described_class.new(user, spot, start).last_bait).to be_nil
    end

    it 'keeps a bait caught exactly 12 hours ago' do
      log(bass, caught_at: 12.hours.ago, created_at: 12.hours.ago, bait_used: 'Edge spoon')

      expect(described_class.new(user, spot, start).last_bait).to eq('Edge spoon')
    end

    it 'last_bait keeps a bait from this session even when it was caught over 12 hours ago' do
      since = start - 13.hours
      log(bass, caught_at: 14.hours.ago, created_at: since + 1.minute, bait_used: 'Back-logged frog')
      log(bass, caught_at: 13.hours.ago, created_at: since - 1.minute, bait_used: 'Before session')

      expect(described_class.new(user, spot, since).last_bait).to eq('Back-logged frog')
    end

    it 'last_bait ignores a recent bait of another angler or at another spot' do
      create(:catch, user: user, fish: bass, spot: create(:spot, users: [user]), caught_at: 1.minute.ago,
                     bait_used: 'Elsewhere jig')
      create(:catch, fish: bass, spot: spot, caught_at: 1.minute.ago, bait_used: 'Stranger spoon')

      expect(described_class.new(user, spot, start).last_bait).to be_nil
    end

    # QA (S2F-041): the card orders by caught_at, then id.
    it 'last_bait breaks a caught_at tie by the newer catch' do
      same = 2.hours.ago
      log(bass, caught_at: same, created_at: same, bait_used: 'First tied')
      log(bass, caught_at: same, created_at: same, bait_used: 'Second tied')

      expect(described_class.new(user, spot, start).last_bait).to eq('Second tied')
    end

    it 'is nil when no catch at the spot had a bait' do
      log(bass, bait_used: nil)

      expect(described_class.new(user, spot, start).last_bait).to be_nil
    end
  end

  describe '#duplicate?' do
    it 'duplicate? is true within 3 seconds for the same spot and species, false after or for another species' do
      log(bass, created_at: 2.seconds.ago)
      session = described_class.new(user, spot, start)

      expect(session.duplicate?(bass)).to be(true)
      expect(session.duplicate?(gill)).to be(false)
      travel 2.seconds
      expect(session.duplicate?(bass)).to be(false)
    end

    it 'ignores the same species at another spot' do
      create(:catch, user: user, fish: bass, spot: create(:spot, users: [user]), created_at: Time.current)

      expect(described_class.new(user, spot, start).duplicate?(bass)).to be(false)
    end
  end

  describe '#last_catch' do
    it 'is the newest catch of the session' do
      log(bass, created_at: 1.minute.ago)
      log(bass, created_at: start + 1.second)
      newest = log(gill, created_at: start + 2.seconds)
      travel 5.seconds

      expect(described_class.new(user, spot, start).last_catch).to eq(newest)
    end

    it 'is nil for an empty session' do
      log(bass, created_at: 1.minute.ago)

      expect(described_class.new(user, spot, start).last_catch).to be_nil
    end
  end

  describe '.since' do
    let(:now) { Time.current }

    it 'keeps a valid epoch inside the last 24 hours' do
      expect(described_class.since((now - 1.hour).to_i.to_s, fallback: now)).to eq(now - 1.hour)
    end

    it 'keeps exactly 24 hours ago and exactly now' do
      expect(described_class.since((now - 24.hours).to_i.to_s, fallback: nil)).to eq(now - 24.hours)
      expect(described_class.since(now.to_i.to_s, fallback: nil)).to eq(now)
    end

    it 'falls back for a missing, unparseable, future or too-old value' do
      fallback = now - 24.hours
      [nil, '', 'soon', '12abc', (now + 1.second).to_i.to_s, (now - 24.hours - 1.second).to_i.to_s].each do |raw|
        expect(described_class.since(raw, fallback: fallback)).to eq(fallback), "for #{raw.inspect}"
      end
    end
  end
end
