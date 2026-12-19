# frozen_string_literal: true

require 'rails_helper'

# S2F-100: what "Log a catch" opens with, from the angler's own catches only.
RSpec.describe SmartCatchDefaults do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:spot) { create(:spot, users: [user], name: 'Home Pond') }
  let(:now) { Time.zone.local(2026, 6, 1, 18, 0, 0) }

  around { |example| travel_to(now) { example.run } }

  def species(name)
    create(:fish, name: name)
  end

  def log(fish, **attrs)
    create(:catch, user: user, fish: fish, spot: spot, caught_at: 3.days.ago, **attrs)
  end

  describe '#usual_fish_ids' do
    it 'usual_fish_ids ranks own catches by count then name, at most 5' do
      walleye, bass, crappie, gill, perch, pike = %w[Walleye Bass Crappie Gill Perch Pike].map { |name| species(name) }
      3.times { log(walleye) }
      log(crappie, public: true)
      log(crappie, logged_via: 'bite_mode')
      2.times { log(bass) }
      [gill, perch, pike].each { |fish| log(fish) }
      create(:catch, user: user, fish: gill, spot: nil, caught_at: 1.year.ago) # a spot-less catch counts too

      expect(described_class.new(user).usual_fish_ids).to eq([walleye, bass, crappie, gill, perch].map(&:id))
    end

    it 'usual_fish_ids never counts another angler\'s catches' do
      mine = species('Mine Bass')
      theirs = species('Their Pike')
      log(mine)
      3.times { create(:catch, fish: theirs, spot: spot) } # another angler, even at my spot

      expect(described_class.new(user).usual_fish_ids).to eq([mine.id])
    end

    it 'is empty for an angler with no catches' do
      create(:catch, fish: species('Someone Else'))

      expect(described_class.new(user).usual_fish_ids).to eq([])
    end
  end

  describe '#recent_spot' do
    it 'recent_spot takes the newest own catch inside 12 hours' do
      other = create(:spot, users: [user], name: 'Back Creek')
      fish = species('Bass')
      log(fish, caught_at: 3.hours.ago)
      create(:catch, user: user, fish: fish, spot: other, caught_at: 1.hour.ago)
      create(:catch, fish: fish, spot: create(:spot, :public), caught_at: 1.minute.ago) # another angler

      expect(described_class.new(user, now: now).recent_spot).to eq(other)
    end

    it 'breaks a caught_at tie by the newer catch and keeps a catch exactly 12 hours old' do
      other = create(:spot, users: [user], name: 'Back Creek')
      fish = species('Bass')
      log(fish, caught_at: 12.hours.ago)
      expect(described_class.new(user, now: now).recent_spot).to eq(spot)

      create(:catch, user: user, fish: fish, spot: other, caught_at: 12.hours.ago)
      expect(described_class.new(user, now: now).recent_spot).to eq(other)
    end

    it 'recent_spot is nil outside 12 hours, without a spot, or for an unowned spot' do
      fish = species('Bass')
      log(fish, caught_at: 12.hours.ago - 1.second)
      expect(described_class.new(user, now: now).recent_spot).to be_nil

      # Only the single newest catch counts: a spot-less one hides an older catch at a spot.
      log(fish, caught_at: 2.hours.ago)
      create(:catch, user: user, fish: fish, spot: nil, caught_at: 1.hour.ago)
      expect(described_class.new(user, now: now).recent_spot).to be_nil

      gone = create(:spot, users: [user, create(:user)], name: 'Sold Lease')
      create(:catch, user: user, fish: fish, spot: gone, caught_at: 30.minutes.ago)
      UserSpot.where(user: user, spot: gone).delete_all
      expect(described_class.new(user, now: now).recent_spot).to be_nil
    end

    it 'ignores a catch dated after now' do
      fish = species('Bass')
      log(fish, caught_at: 2.hours.ago)
      create(:catch, user: user, fish: fish, spot: create(:spot, users: [user]), caught_at: 1.hour.from_now)

      expect(described_class.new(user, now: now).recent_spot).to eq(spot)
    end

    it 'is nil for an angler with no catches' do
      expect(described_class.new(user, now: now).recent_spot).to be_nil
    end
  end

  describe '#recent_baits' do
    it 'maps each own spot to its newest recent own bait' do
      other = create(:spot, users: [user], name: 'Back Creek')
      stale = create(:spot, users: [user], name: 'Old Hole')
      fish = species('Bass')
      log(fish, caught_at: 2.hours.ago, bait_used: 'Old worm')
      log(fish, caught_at: 1.hour.ago, bait_used: 'Wacky Senko')
      create(:catch, user: user, fish: fish, spot: other, caught_at: 5.hours.ago, bait_used: 'Chatterbait')
      create(:catch, user: user, fish: fish, spot: stale, caught_at: 13.hours.ago, created_at: 13.hours.ago,
                     bait_used: 'Stale spoon')
      create(:catch, fish: fish, spot: create(:spot, :public), caught_at: 1.minute.ago, bait_used: 'Stranger jig')

      expect(described_class.new(user,
                                 now: now).recent_baits).to eq(spot.id => 'Wacky Senko', other.id => 'Chatterbait')
    end
  end
end
