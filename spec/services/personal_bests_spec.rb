# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PersonalBests do
  include ActiveSupport::Testing::TimeHelpers
  include QueryCounter

  let(:user) { create(:user) }
  let(:crappie) { create(:fish, name: 'Black Crappie') }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }

  around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

  # attrs may name another user: or fish:.
  def log(length: nil, weight: nil, at: 1.day.ago, **attrs)
    create(:catch, user: user, fish: crappie, length: length, weight: weight, caught_at: at, **attrs)
  end

  def best(fish = crappie) = described_class.new(user).best_for(fish.id)

  def pb(fish = crappie) = described_class.new(user).pb_for(fish.id)

  describe 'ranking' do
    it 'ranks by length, then weight, then newer, then id' do
      log(length: 14, weight: 9)
      log(length: 15, weight: 1, at: 3.days.ago)
      heavier = log(length: 15, weight: 2, at: 5.days.ago)
      expect(best).to eq(heavier)

      newer = log(length: 15, weight: 2, at: 2.days.ago)
      expect(best).to eq(newer)

      same_time = log(length: 15, weight: 2, at: 2.days.ago)
      expect(best).to eq(same_time)
    end

    it 'ranks a missing weight below any weight in a length tie' do
      log(length: 15, weight: nil, at: 1.hour.ago)
      weighed = log(length: 15, weight: 0.1, at: 9.days.ago)

      expect(best).to eq(weighed)
    end

    it 'ranks any length above a heavier catch without one' do
      longest = log(length: 10, weight: nil)
      log(length: nil, weight: 9)

      expect(best).to eq(longest)
    end

    it 'falls back to weight when no catch of the species has a length' do
      log(weight: 2.4, at: 3.days.ago)
      heaviest = log(weight: 3.1, at: 9.days.ago)
      expect(best).to eq(heaviest)

      newer = log(weight: 3.1, at: 1.day.ago)
      expect(best).to eq(newer)
    end

    it 'ignores catches without a length or weight' do
      log(length: nil, weight: nil)
      expect(best).to be_nil
      expect(pb).to be_nil

      measured = log(weight: 1)
      log(length: nil, weight: nil, at: 1.minute.ago)
      expect(best).to eq(measured)
    end

    it "counts the angler's private catches" do
      log(length: 12, public: true)
      private_best = log(length: 20, public: false)

      expect(pb).to eq(private_best)
    end

    it 'counts catches under review' do
      log(length: 12)
      reviewed = log(length: 20, public: true)
      create(:report, reportable: reviewed)

      expect(pb).to eq(reviewed)
    end

    it "never counts another angler's catches" do
      other = create(:user)
      log(length: 30, user: other)
      log(length: 31, user: other)
      mine = log(length: 10)

      expect(best).to eq(mine)
      expect(pb).to be_nil
    end

    it 'ranks each species on its own' do
      log(length: 30, fish: bass)
      only_crappie = log(length: 8)

      expect(best).to eq(only_crappie)
      expect(best(bass).length).to eq(30)
    end

    it 'no PB with only one measured catch of the species' do
      log(length: 12)
      log(length: nil, weight: nil)

      expect(best).to be_present
      expect(pb).to be_nil
      expect(described_class.for_catches(user.catches.to_a, viewer: user).pb?(best)).to be(false)
    end

    it 'the winner is a PB once a second measured catch exists' do
      first = log(length: 12)
      log(weight: 1)

      expect(pb).to eq(first)
    end

    it 'recomputes after an edit (nothing stored)' do
      first = log(length: 12)
      second = log(length: 14)
      expect(pb).to eq(second)

      second.update!(length: 10)
      expect(pb).to eq(first)

      second.update!(length: nil, weight: nil)
      expect(pb).to be_nil

      second.update!(length: 13, fish: bass)
      expect(pb).to be_nil
      expect(best).to eq(first)
    end
  end

  describe '.sort_key' do
    it 'orders rows the same way the SQL ranking does' do
      row = Data.define(:id, :length, :weight, :caught_at)
      at = 1.day.ago
      rows = [row.new(1, nil, 9, at), row.new(2, 15, nil, at), row.new(3, 15, 1, at - 1),
              row.new(4, 15, 1, at), row.new(5, 15, 1, at)]

      expect(rows.max_by { |r| described_class.sort_key(r) }.id).to eq(5)
      expect(rows.sort_by { |r| described_class.sort_key(r) }.map(&:id)).to eq([1, 2, 3, 4, 5])
    end
  end

  describe '.for_catches' do
    it 'marks only the PB of each angler and species' do
      other = create(:user)
      small = log(length: 10)
      big = log(length: 16)
      lone_bass = log(length: 20, fish: bass)
      theirs_small = log(length: 30, user: other, public: true)
      theirs_big = log(length: 31, user: other, public: true)

      result = described_class.for_catches([small, big, lone_bass, theirs_small, theirs_big], viewer: user)

      expect([small, big, lone_bass, theirs_small, theirs_big].map { |c| result.pb?(c) })
        .to eq([false, true, false, false, true])
    end

    it 'finds the PB even when it is not among the given catches' do
      small = log(length: 10)
      big = log(length: 16)

      result = described_class.for_catches([small], viewer: user)

      expect(result.pb?(small)).to be(false)
      expect(result.pb?(big)).to be(true)
    end

    # S2F-152 extends S2F-150's one-query example: the viewer is one of the
    # anglers (full ranking) and the others are ranked on public catches only.
    it '.for_catches(catches, viewer:) answers pb? for several anglers in one query' do
      anglers = [user] + create_list(:user, 3)
      fishes = [crappie, bass, create(:fish)]
      page = anglers.product(fishes, [10, 12]).map do |angler, fish, length|
        log(user: angler, fish: fish, length: length, public: true)
      end
      hidden = anglers.map { |angler| log(user: angler, length: 30) }

      result = nil
      expect(count_queries { result = described_class.for_catches(page, viewer: user) }).to eq(1)
      # The viewer's own crappie PB is their private 30 in; the others' is their public 12 in.
      expect(page.count { |c| result.pb?(c) }).to eq(11)
      expect(hidden.map { |c| result.pb?(c) }).to eq([true, false, false, false])
    end

    it 'queries nothing for an empty page' do
      result = nil
      viewer = user
      expect(count_queries { result = described_class.for_catches([], viewer: viewer) }).to eq(0)
      expect(result.pb?(log(length: 1))).to be(false)
    end
  end

  # S2F-152: to a viewer who is not the owner, only the owner's public,
  # not-under-review measured catches rank (winner and two-catch count alike).
  describe '.for_catches with a viewer' do
    let(:viewer) { create(:user) }

    it '.for_catches with a non-owner viewer ranks only public, not-under-review catches' do
      log(length: 10, public: true)
      shown = log(length: 15, public: true)
      log(length: 20, public: false)
      reviewed = log(length: 25, public: true)
      create(:report, reportable: reviewed)

      result = described_class.for_catches([shown], viewer: viewer)

      expect(result.pb?(shown)).to be(true)
      expect(result.ids).to eq(Set[shown.id])
    end

    it '.for_catches with a non-owner viewer counts only public, not-under-review catches ' \
       'toward the two-catch minimum' do
      shown = log(length: 15, public: true)
      log(length: 9, public: false)
      reviewed = log(length: 8, public: true)
      create(:report, reportable: reviewed)

      expect(described_class.for_catches([shown], viewer: viewer).ids).to be_empty

      second = log(length: 12, public: true)
      expect(described_class.for_catches([shown, second], viewer: viewer).ids).to eq(Set[shown.id])
    end

    it '.for_catches with a nil viewer ranks like any other non-owner' do
      shown = log(length: 15, public: true)
      log(length: 12, public: true)
      log(length: 20, public: false)

      expect(described_class.for_catches([shown], viewer: nil).ids).to eq(Set[shown.id])
    end

    it '.for_catches with the owner as viewer keeps the full ranking (S2F-150 results unchanged)' do
      shown = log(length: 15, public: true)
      private_best = log(length: 20, public: false)
      reviewed = log(length: 25, public: true)
      create(:report, reportable: reviewed)

      result = described_class.for_catches([shown, private_best], viewer: user)

      expect(result.ids).to eq(Set[reviewed.id])
      expect(result.ids).to eq(described_class.new(user).pb_for(crappie.id).then { |pb| Set[pb.id] })
    end

    it 'a resolved report no longer hides a catch from the ranking' do
      shown = log(length: 15, public: true)
      log(length: 12, public: true)
      cleared = log(length: 25, public: true)
      create(:report, reportable: cleared, status: :dismissed)

      expect(described_class.for_catches([shown], viewer: viewer).ids).to eq(Set[cleared.id])
    end
  end

  describe '.for_owner' do
    it "marks only the viewer's own PBs" do
      other = create(:user)
      log(length: 10)
      mine = log(length: 16)
      log(length: 30, user: other)
      theirs = log(length: 31, user: other)

      result = described_class.for_owner(user, [mine, theirs])

      expect(result.pb?(mine)).to be(true)
      expect(result.pb?(theirs)).to be(false)
    end

    it 'is nil with personal_bests off for the viewer' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, user).and_return(false)
      log(length: 10)

      expect(described_class.for_owner(user, [log(length: 16)])).to be_nil
    end
  end

  describe '#announcement_for' do
    def announce(record, previous) = described_class.announcement_for(record, previous_best: previous)

    it 'names the new length, the old length and its month' do
      old = log(length: 12.5, weight: 1, at: Time.zone.local(2026, 3, 14))
      record = log(length: 15.0, weight: 0.5)

      expect(announce(record, old)).to eq('New personal best Black Crappie: 15 in (was 12.5 in, March 2026).')
    end

    it 'uses weights when the ranking was by weight' do
      old = log(weight: 2.0, at: Time.zone.local(2025, 11, 2))
      record = log(weight: 2.4)

      expect(announce(record, old)).to eq('New personal best Black Crappie: 2.4 lb (was 2 lb, November 2025).')
    end

    it 'names the old weight when the new best is the first with a length' do
      old = log(weight: 2.0, at: Time.zone.local(2025, 11, 2))
      record = log(length: 9)

      expect(announce(record, old)).to eq('New personal best Black Crappie: 9 in (was 2 lb, November 2025).')
    end

    it 'says it ties when every measurement is equal' do
      expect(announce(log(length: 15, weight: nil), log(length: 15, weight: nil)))
        .to eq('Ties your personal best Black Crappie: 15 in.')
      expect(announce(log(length: nil, weight: 2.4), log(length: nil, weight: 2.4)))
        .to eq('Ties your personal best Black Crappie: 2.4 lb.')
    end

    it 'is no tie when only the length is equal' do
      old = log(length: 15, weight: 1, at: Time.zone.local(2026, 1, 31))

      expect(announce(log(length: 15, weight: 2), old))
        .to eq('New personal best Black Crappie: 15 in (was 15 in, January 2026).')
    end

    it 'says nothing without a previous best' do
      expect(announce(log(length: 15), nil)).to be_nil
    end
  end

  # S2F-151: the logbook's "Your species" list.
  describe '#species_summary' do
    def summary = described_class.new(user).species_summary

    it '#species_summary counts each species once, private catches included' do
      log(length: 12, public: true)
      log(length: nil, public: false)
      log(weight: 1, fish: bass, public: false)
      log(length: 40, user: create(:user))

      rows = summary

      expect(rows.size).to eq(2)
      expect(rows.to_h { |row| [row.name, row.catch_count] }).to eq('Black Crappie' => 2, 'Largemouth Bass' => 1)
    end

    it '#species_summary uses the shared ranking' do
      log(length: 14, weight: 9)
      log(length: 15, weight: 1, at: 3.days.ago)
      heavier = log(length: 15, weight: 2.5, at: Time.zone.local(2026, 3, 4, 9, 0, 0))
      log(length: nil, weight: nil, at: 1.minute.ago)

      row = summary.sole

      expect(row).to have_attributes(fish_id: crappie.id, catch_count: 4, best_id: heavier.id, length: 15.0,
                                     weight: 2.5, caught_at: heavier.caught_at)
      expect(row.best_id).to eq(described_class.new(user).best_for(crappie.id).id)
      expect(row.best?).to be(true)
    end

    it '#species_summary shows a best with a single measured catch' do
      only = log(weight: 2.4)

      expect(summary.sole).to have_attributes(best_id: only.id, length: nil, weight: 2.4, best?: true)
    end

    it '#species_summary has no best for a species without a length or weight' do
      log(length: nil, weight: nil)
      log(length: nil, weight: nil, at: 2.days.ago)

      expect(summary.sole).to have_attributes(catch_count: 2, best_id: nil, length: nil, weight: nil,
                                              caught_at: nil, best?: false)
    end

    it '#species_summary orders by species name' do
      walleye = create(:fish, name: 'Walleye')
      bluegill = create(:fish, name: 'bluegill')
      log(length: 1, fish: walleye)
      log(length: 1, fish: bass)
      log(length: 1, fish: bluegill)
      log(length: 1)

      expect(summary.map(&:name)).to eq(['Black Crappie', 'bluegill', 'Largemouth Bass', 'Walleye'])
    end

    it '#species_summary is empty without catches' do
      log(length: 10, user: create(:user))

      expect(summary).to eq([])
    end

    describe '.species_summary_for' do
      it "is the owner's rows when their logbook page has a catch" do
        log(length: 10)

        expect(described_class.species_summary_for(user, user.catches).map(&:name)).to eq(['Black Crappie'])
      end

      it 'is nil, without a ranking query, for an empty page' do
        log(length: 10)
        queries = nil

        expect(count_queries { queries = described_class.species_summary_for(user, user.catches.none) }).to eq(0)
        expect(queries).to be_nil
      end

      it 'is nil with personal_bests off for the owner' do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, user).and_return(false)
        log(length: 10)

        expect(described_class.species_summary_for(user, user.catches)).to be_nil
      end
    end

    it '#species_summary runs at most two queries' do
      fishes = [crappie, bass] + create_list(:fish, 4)
      fishes.each_with_index do |fish, i|
        log(fish: fish, length: 10 + i)
        log(fish: fish, weight: i + 1)
        log(fish: fish)
      end

      rows = nil
      expect(count_queries { rows = summary }).to be <= 2
      expect(rows.size).to eq(6)
      expect(rows.map(&:catch_count).uniq).to eq([3])
    end
  end
end
