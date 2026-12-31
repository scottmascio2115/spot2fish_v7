# frozen_string_literal: true

require 'rails_helper'

# "What works here" (S2F-060): the rules behind the panel on an own spot page,
# read from the viewer's own catches at that spot only.
RSpec.describe SpotPatterns do
  include ActiveSupport::Testing::TimeHelpers
  include QueryCounter

  let(:now) { Time.zone.local(2026, 6, 15, 12, 0, 0) }
  let(:user) { create(:user) }
  let(:spot) { create(:spot, users: [user]) }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }
  let(:gill) { create(:fish, name: 'Bluegill') }
  let(:crappie) { create(:fish, name: 'Black Crappie') }
  let(:perch) { create(:fish, name: 'Yellow Perch') }

  around { |example| travel_to(now) { example.run } }

  # A catch by `owner` (default: the viewer) at `where` (default: the spot);
  # unmeasured and without bait unless given.
  def log(owner: user, where: spot, bait: nil, at: 3.days.ago, **measures)
    create(:catch, user: owner, spot: where, fish: bass, bait_used: bait, caught_at: at, length: nil, weight: nil,
                   **measures)
  end

  def patterns = described_class.new(user, spot)

  it "counts only the given user's catches at the given spot" do
    co_owner = create(:user)
    spot.users << co_owner
    other_spot = create(:spot, users: [user])
    log(fish: bass, bait: 'Senko')
    log(fish: bass, bait: 'Senko', owner: co_owner)
    log(fish: gill, bait: 'Worm', owner: create(:user))
    log(fish: crappie, bait: 'Jig', where: other_spot)
    log(fish: crappie, bait: 'Jig', where: nil)

    expect(patterns.count).to eq(1)
    expect(patterns.top_species).to eq([['Largemouth Bass', 1]])
    expect(patterns.top_baits).to eq([['Senko', 1]])
  end

  it 'counts private and public catches alike' do
    log
    create(:catch, :public, user: user, spot: spot, fish: gill, caught_at: 1.day.ago)

    expect(patterns.count).to eq(2)
  end

  describe '#ready?' do
    it 'is ready from three catches, not before' do
      2.times { log }
      expect(patterns).not_to be_ready
      log
      expect(patterns).to be_ready
      expect(patterns.count).to eq(3)
    end

    it 'is not ready with no catches' do
      expect(patterns.count).to eq(0)
      expect(patterns).not_to be_ready
    end
  end

  it 'orders species by count then name' do
    3.times { log(fish: perch) }
    log(fish: gill)
    log(fish: crappie)
    log(fish: bass)
    3.times { log(fish: bass) }

    # Bass 4, Perch 3, then three species tied at 1: Black Crappie and Bluegill
    # come first by name, so only Black Crappie makes the top three.
    expect(patterns.top_species).to eq([['Largemouth Bass', 4], ['Yellow Perch', 3], ['Black Crappie', 1]])
  end

  it 'lists fewer than three species when there are fewer' do
    log(fish: gill)
    expect(patterns.top_species).to eq([['Bluegill', 1]])
  end

  it 'folds bait case and whitespace and ignores blanks' do
    log(bait: '  Green Pumpkin  Senko')
    log(bait: 'green pumpkin senko')
    log(bait: "GREEN pumpkin\tsenko ")
    log(bait: 'spinnerbait')
    log(bait: 'Spinnerbait')
    log(bait: 'Nightcrawler')
    log(bait: 'crankbait')
    log(bait: '   ')
    log(bait: '')
    log(bait: nil)

    # Nightcrawler and crankbait tie at 1: crankbait wins on the folded text.
    expect(patterns.top_baits).to eq([['Green pumpkin senko', 3], ['Spinnerbait', 2], ['Crankbait', 1]])
  end

  it 'orders months by count then calendar order' do
    2.times { log(at: Time.zone.local(2026, 9, 10)) }
    log(at: Time.zone.local(2026, 5, 3))
    log(at: Time.zone.local(2026, 3, 1))
    log(at: Time.zone.local(2025, 9, 20))
    log(at: Time.zone.local(2025, 5, 20))

    # September 3, May 2, March 1.
    expect(patterns.best_months).to eq([9, 5])
  end

  it 'breaks a month tie by calendar order, not by recency' do
    log(at: Time.zone.local(2026, 6, 1))
    log(at: Time.zone.local(2026, 2, 1))
    log(at: Time.zone.local(2025, 11, 1))

    expect(patterns.best_months).to eq([2, 6])
  end

  # S2F-230: 8:30 PM on the last day of a month is the next month in UTC.
  describe "in the catch's own zone" do
    let(:evening) { Time.utc(2026, 6, 1, 3, 30) } # May 31, 8:30 PM in Los Angeles

    it 'best_months and the personal best count the evening of a month end in its month' do
      log(at: evening, length: 20, caught_at_zone: 'America/Los_Angeles')

      expect(patterns.best_months).to eq([5])
      expect(patterns.personal_best.local_caught_at.to_date).to eq(Date.new(2026, 5, 31))
    end

    it 'reads a catch without a zone in UTC, next to one with a zone' do
      2.times { log(at: evening) }
      log(at: evening, caught_at_zone: 'America/Los_Angeles')

      expect(patterns.best_months).to eq([6, 5])
    end

    it 'last_caught_today? means today where the last catch was' do
      travel_to(Time.utc(2026, 6, 16, 3, 45)) # June 15, 8:45 PM in Los Angeles
      expect(patterns.last_caught_today?).to be(false)

      log(at: Time.utc(2026, 6, 15, 14), caught_at_zone: 'America/Los_Angeles') # that morning
      expect(patterns.last_caught_today?).to be(true)

      log(at: Time.utc(2026, 6, 15, 15)) # in UTC that was yesterday
      expect(patterns.last_caught_today?).to be(false)

      travel_to(Time.utc(2026, 6, 16, 7, 1)) # past midnight in Los Angeles
      log(at: Time.utc(2026, 6, 16, 6, 59), caught_at_zone: 'America/Los_Angeles')
      expect(patterns.last_caught_today?).to be(false)
    end
  end

  describe 'personal best prefers length, then weight, then leaves it out' do
    # S2F-154: the weight-only 12 lb catch this example also had would now put
    # the spot on weight (mixed-measures rule), so it is length-bearing here.
    it 'takes the longest catch with a length, even when another one is heavier' do
      log(fish: gill, length: 9, weight: 9)
      longest = log(fish: bass, length: 22, weight: 4, at: Time.zone.local(2026, 5, 3))
      log(fish: gill, length: 8, weight: 12)

      best = patterns.personal_best
      expect(best.id).to eq(longest.id)
      expect(best.length).to eq(22)
      expect(best.caught_at).to eq(Time.zone.local(2026, 5, 3))
      expect(patterns.species_name(best.fish_id)).to eq('Largemouth Bass')
    end

    it 'breaks a length tie by the heavier catch, then the newer one' do
      log(length: 20, weight: 3, at: 5.days.ago)
      heavier = log(length: 20, weight: 4, at: 9.days.ago)
      expect(patterns.personal_best.id).to eq(heavier.id)

      newer = log(length: 20, weight: 4, at: 2.days.ago)
      expect(described_class.new(user, spot).personal_best.id).to eq(newer.id)
    end

    it 'counts a missing weight as lighter in a length tie' do
      log(length: 20, weight: nil, at: 1.day.ago)
      weighed = log(length: 20, weight: 1, at: 5.days.ago)

      expect(patterns.personal_best.id).to eq(weighed.id)
    end

    it 'falls back to the heaviest catch with a weight, newer on a tie' do
      log(fish: gill, weight: 2)
      log(fish: bass, weight: 5.5, at: 8.days.ago)
      newest_heavy = log(fish: crappie, weight: 5.5, at: 4.days.ago)

      best = patterns.personal_best
      expect(best.id).to eq(newest_heavy.id)
      expect(best.length).to be_nil
      expect(best.weight).to eq(5.5)
      expect(patterns.species_name(best.fish_id)).to eq('Black Crappie')
    end

    it 'leaves it out when no catch is measured' do
      3.times { log }
      expect(patterns.personal_best).to be_nil
      expect(patterns.personal_best_measure).to be_nil
    end

    # S2F-154: the spot's catches rank by weight once one of them is weight-only.
    it '#personal_best uses PersonalBests.best_of' do
      log(fish: gill, length: 9)
      weighed = log(fish: bass, weight: 5)
      allow(PersonalBests).to receive(:best_of).and_call_original

      expect(patterns.personal_best.id).to eq(weighed.id)
      expect(PersonalBests).to have_received(:best_of).once
    end

    it 'ranks by weight and names the weight when the spot has a weight-only catch' do
      log(fish: gill, weight: 2)
      best = log(fish: bass, length: 20, weight: 6)
      log(fish: crappie, length: 25)

      expect(patterns.personal_best.id).to eq(best.id)
      expect(patterns.personal_best_measure).to eq(:weight)
    end

    it 'names the length when every measured catch has one' do
      log(length: 20, weight: 6)
      log(length: 21)

      expect(patterns.personal_best_measure).to eq(:length)
    end
  end

  it 'last catch is the newest caught_at' do
    log(at: 12.days.ago)
    log(at: 2.days.ago)
    log(at: 30.days.ago)

    expect(patterns.last_caught_at).to eq(2.days.ago)
  end

  it 'omits empty lines' do
    3.times { log(bait: ' ') }

    expect(patterns.top_baits).to eq([])
    expect(patterns.personal_best).to be_nil
    expect(patterns.top_species).to eq([['Largemouth Bass', 3]])
  end

  it 'answers empty for an angler with no catches at the spot' do
    expect(patterns.top_species).to eq([])
    expect(patterns.top_baits).to eq([])
    expect(patterns.best_months).to eq([])
    expect(patterns.personal_best).to be_nil
    expect(patterns.last_caught_at).to be_nil
  end

  it 'uses at most 2 queries for 25 catches across 5 species' do
    species = [bass, gill, crappie, perch, create(:fish, name: 'Rock Bass')]
    25.times { |i| log(fish: species[i % 5], bait: "Bait #{i % 4}", length: 10 + i, weight: 1 + i, at: i.days.ago) }

    fresh = described_class.new(user, spot)
    queries = count_queries do
      fresh.count
      fresh.ready?
      fresh.top_species
      fresh.top_baits
      fresh.best_months
      best = fresh.personal_best
      fresh.species_name(best.fish_id)
      fresh.last_caught_at
      # Memoised: asking again sends nothing.
      fresh.top_species
      fresh.personal_best
    end

    expect(queries).to be <= 2
    expect(fresh.count).to eq(25)
  end

  it 'asks only for the plucked columns when there is nothing to name' do
    empty = patterns
    expect(count_queries { empty.top_species }).to eq(1)
  end

  # S2F-062: who sees the panel, and the "shown" marker the admin panel counts.
  describe '.visible_to?' do
    it 'is true only for an owner or co-owner with spot_patterns on' do
      co_owner = create(:user)
      spot.users << co_owner
      viewer = create(:user)
      public_spot = create(:spot, :public, users: [user])

      expect(described_class.visible_to?(user, spot)).to be(true)
      expect(described_class.visible_to?(co_owner, spot)).to be(true)
      expect(described_class.visible_to?(viewer, public_spot)).to be(false)
      expect(described_class.visible_to?(nil, public_spot)).to be(false)

      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:spot_patterns, user).and_return(false)
      expect(described_class.visible_to?(user, spot)).to be(false)
    end
  end

  describe '.mark_shown!' do
    def seen_at = user.reload.spot_patterns_seen_at

    it 'mark_shown! writes seen_at only for a visible panel and at most hourly, without touching updated_at' do
      updated_at = user.reload.updated_at
      expect(seen_at).to be_nil

      described_class.mark_shown!(user, spot)
      expect(seen_at).to eq(now)
      expect(user.reload.updated_at).to eq(updated_at)

      # Within the hour (up to and including 59:59 later): nothing is written.
      travel_to(now + 59.minutes + 59.seconds)
      expect(count_queries { described_class.mark_shown!(user, spot) }).to eq(0)
      expect(seen_at).to eq(now)

      # An hour later exactly: written again.
      later = now + described_class::SEEN_THROTTLE
      described_class.mark_shown!(user, spot, now: later)
      expect(seen_at).to eq(later)
      expect(user.reload.updated_at).to eq(updated_at)
    end

    it 'writes nothing for a non-owner, a signed-out visitor or with spot_patterns off' do
      viewer = create(:user)
      public_spot = create(:spot, :public, users: [user])

      expect(count_queries { described_class.mark_shown!(viewer, public_spot) }).to be <= 1
      expect(viewer.reload.spot_patterns_seen_at).to be_nil
      expect { described_class.mark_shown!(nil, public_spot) }.not_to raise_error

      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:spot_patterns, user).and_return(false)
      described_class.mark_shown!(user, spot)
      expect(seen_at).to be_nil
    end

    it 'writes with a single UPDATE of the column alone' do
      user.reload
      spot.reload
      statements = sql_queries { described_class.mark_shown!(user, spot) }
      writes = statements.grep(/\A\s*UPDATE/i)

      expect(writes.size).to eq(1)
      expect(writes.first).to include('spot_patterns_seen_at')
      expect(writes.first).not_to include('updated_at')
    end

    it 'SEEN_THROTTLE is one hour' do
      expect(described_class::SEEN_THROTTLE).to eq(1.hour)
    end
  end
end
