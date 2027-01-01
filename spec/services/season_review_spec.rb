# frozen_string_literal: true

require 'rails_helper'

# "Your 2026 on the water" (S2F-240): one angler's year, from their own logbook.
RSpec.describe SeasonReview do
  include ActiveSupport::Testing::TimeHelpers
  include QueryCounter

  let(:user) { create(:user) }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }
  let(:gill) { create(:fish, name: 'bluegill') }
  let(:crappie) { create(:fish, name: 'Black Crappie') }

  around { |example| travel_to(Time.utc(2026, 11, 15, 12)) { example.run } }

  def at(month, day, hour = 12, year: 2026) = Time.utc(year, month, day, hour)

  # A catch by `owner`; unmeasured, without bait or spot unless given.
  def log(owner: user, when_caught: at(6, 10), **attributes)
    create(:catch, user: owner, caught_at: when_caught,
                   fish: bass, spot: nil, bait_used: nil, length: nil, weight: nil, **attributes)
  end

  def review(year = 2026) = described_class.new(user, year)

  it 'counts catches, species, months and baits of the year only' do
    log(when_caught: at(5, 1), bait_used: 'Senko', public: true)
    log(when_caught: at(5, 9), bait_used: ' senko ')
    log(when_caught: at(9, 2), bait_used: 'Worm', fish: gill)
    log(when_caught: at(7, 1, year: 2025), bait_used: 'Frog', fish: crappie)
    log(when_caught: at(6, 1), bait_used: 'Jig', owner: create(:user))

    expect(review.count).to eq(3)
    expect(review.species.map { |row| [row.name, row.catch_count] }).to eq([['Largemouth Bass', 2], ['bluegill', 1]])
    expect(review.catches_by_month).to eq([0, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0])
    expect(review.busiest_month_count).to eq(2)
    expect(review.top_baits).to eq([['Senko', 2], ['Worm', 1]])
    expect(review(2025).species.map(&:name)).to eq(['Black Crappie'])
  end

  it 'lists the species with the most catches first, then by name' do
    walleye = create(:fish, name: 'Walleye')
    2.times { log(fish: walleye) }
    [bass, gill, crappie].each { |fish| log(fish: fish) }

    expect(review.species.map(&:name)).to eq(['Walleye', 'Black Crappie', 'bluegill', 'Largemouth Bass'])
  end

  it 'lists at most three baits' do
    %w[Senko Worm Jig Frog].each { |bait| log(bait_used: bait) }

    expect(review.top_baits.map(&:first)).to eq(%w[Frog Jig Senko])
  end

  it 'counts a catch under review: it is their own logbook' do
    create(:report, reportable: log(public: true))

    expect(review.count).to eq(1)
  end

  it "ranks each species by PersonalBests over that year's catches" do
    log(length: 30, when_caught: at(8, 1, year: 2025))
    log(length: 20, weight: 4)
    best = log(weight: 5, when_caught: at(4, 2))
    log(length: 25)

    row = review.species.sole
    expect(row).to have_attributes(catch_count: 3, best_id: best.id, length: nil, weight: 5.0, caught_at: at(4, 2))
  end

  it 'a species without a size has no best' do
    2.times { log }

    expect(review.species.sole).to have_attributes(catch_count: 2, best?: false, best_id: nil)
  end

  describe 'the day a catch counts on' do
    it "New Year's Eve and New Year's Day fall in the years their cards show" do
      log(when_caught: Time.utc(2025, 12, 31, 23, 59, 59))
      log(when_caught: Time.utc(2026, 1, 1, 0, 0, 0))
      log(when_caught: Time.utc(2026, 12, 31, 23, 59, 59))
      log(when_caught: Time.utc(2027, 1, 1, 0, 0, 0))

      expect(review(2025).catches_by_month).to eq(([0] * 11) + [1])
      expect(review(2026).catches_by_month).to eq([1] + ([0] * 10) + [1])
      expect(review(2026).species.sole.catch_count).to eq(2)
    end

    it 'a month end falls in the month its card shows' do
      log(when_caught: Time.utc(2026, 4, 30, 23, 59, 59))
      log(when_caught: Time.utc(2026, 5, 1, 0, 0, 0))

      expect(review.catches_by_month[3, 2]).to eq([1, 1])
    end

    # S2F-230: the card shows the day it was where the fish was caught.
    it "8 pm on New Year's Eve in Chicago is December of the old year" do
      log(when_caught: Time.utc(2026, 1, 1, 2), caught_at_zone: 'America/Chicago')

      expect(review(2025).catches_by_month).to eq(([0] * 11) + [1])
      expect(review(2026)).not_to be_any
    end

    it "8 am on New Year's Day in Auckland is January of the new year" do
      log(when_caught: Time.utc(2025, 12, 31, 19), caught_at_zone: 'Pacific/Auckland')

      expect(review(2026).catches_by_month).to eq([1] + ([0] * 11))
      expect(review(2025)).not_to be_any
    end

    # UTC+14 and UTC-12: the furthest a catch's own day is from the UTC one.
    it 'finds the first and last second of the year in the zones furthest from UTC' do
      log(when_caught: Time.utc(2025, 12, 31, 9, 59, 59), caught_at_zone: 'Pacific/Kiritimati')
      log(when_caught: Time.utc(2025, 12, 31, 10), caught_at_zone: 'Pacific/Kiritimati')
      log(when_caught: Time.utc(2027, 1, 1, 11, 59, 59), caught_at_zone: 'Etc/GMT+12')
      log(when_caught: Time.utc(2027, 1, 1, 12), caught_at_zone: 'Etc/GMT+12')

      expect(review(2026).catches_by_month).to eq([1] + ([0] * 10) + [1])
    end

    it "a month end falls in the month of the catch's own zone, and so does the best's date" do
      log(when_caught: Time.utc(2026, 6, 1, 3, 30), caught_at_zone: 'America/Los_Angeles', length: 20)

      expect(review.catches_by_month[4, 2]).to eq([1, 0])
      expect(review.species.sole.caught_at.to_date).to eq(Date.new(2026, 5, 31))
    end
  end

  describe '#ready?' do
    it 'is ready from three catches, not before' do
      2.times { log }
      expect(review).not_to be_ready
      log
      expect(review).to be_ready
    end
  end

  describe '#top_spot' do
    let(:cove) { create(:spot, users: [user], name: 'Dawn Cove') }
    let(:pier) { create(:spot, users: [user], name: 'Old Pier') }

    def log_at(spot, times, **) = times.times { log(spot: spot, **) }

    it 'top spot is the owned spot with the most catches' do
      log_at(cove, 2)
      log_at(pier, 3)
      log_at(cove, 5, when_caught: at(6, 1, year: 2025))
      log(spot: nil)

      expect(review.top_spot).to have_attributes(id: pier.id, name: 'Old Pier', count: 3)
    end

    it 'no top spot with one catch each' do
      log_at(cove, 1)
      log_at(pier, 1)
      2.times { log(spot: nil) }

      expect(review.top_spot).to be_nil
    end

    it 'goes to the lower spot id on a tie' do
      first, second = [cove, pier].sort_by(&:id)
      log_at(second, 2)
      log_at(first, 2)

      expect(review.top_spot.id).to eq(first.id)
    end

    it 'is the next owned spot when the busiest is deleted or no longer co-owned' do
      left = create(:spot, users: [user, create(:user)], name: 'Left Bay')
      log_at(left, 4)
      log_at(cove, 3)
      log_at(pier, 2)
      left.user_spots.find_by!(user: user).destroy!
      cove.update_columns(deleted_at: Time.current)

      expect(review.top_spot.name).to eq('Old Pier')

      pier.update_columns(deleted_at: Time.current)
      expect(review.top_spot).to be_nil
    end

    it 'asks nothing when no spot has two catches, and once however often it is read' do
      log_at(cove, 1)
      single = review.tap(&:count)
      expect(count_queries { 2.times { single.top_spot } }).to eq(0)

      cove.update_columns(deleted_at: Time.current)
      log_at(cove, 1)
      unowned = review.tap(&:count)
      expect(count_queries { 2.times { unowned.top_spot } }).to eq(1)
    end
  end

  it 'runs at most 3 queries however many catches' do
    spots = create_list(:spot, 3, users: [user])
    fishes = [bass, gill, crappie]
    24.times do |i|
      log(fish: fishes[i % 3], spot: spots[i % 3], bait_used: "Bait #{i % 4}", length: 10 + i,
          when_caught: at((i % 12) + 1, 5))
    end

    fresh = review
    queries = count_queries do
      2.times do
        fresh.count
        fresh.ready?
        fresh.species
        fresh.catches_by_month
        fresh.busiest_month_count
        fresh.top_spot
        fresh.top_baits
      end
    end

    expect(queries).to be <= 3
    expect(fresh.count).to eq(24)
  end

  it 'answers empty for a year without catches, with one query' do
    empty = review
    expect(count_queries do
      expect(empty).to have_attributes(count: 0, ready?: false, species: [], top_spot: nil, top_baits: [],
                                       catches_by_month: [0] * 12, busiest_month_count: 0)
    end).to eq(1)
  end

  # S2F-241: for the admin Season review panel.
  describe '.mark_shown!' do
    let(:now) { Time.utc(2026, 11, 15, 12) }

    it 'mark_shown! leaves updated_at alone and runs one UPDATE' do
      user.update_columns(updated_at: at(1, 1))
      queries = sql_queries { described_class.mark_shown!(user) }

      expect(queries.sole).to start_with('UPDATE "users" SET "season_review_seen_at"')
      expect(user.reload).to have_attributes(season_review_seen_at: now, updated_at: at(1, 1))
    end

    it 'writes again from one hour on, not a second before' do
      user.update_columns(season_review_seen_at: now)

      expect(count_queries { described_class.mark_shown!(user, now: now + 1.hour - 1.second) }).to eq(0)
      expect(user.reload.season_review_seen_at).to eq(now)

      described_class.mark_shown!(user, now: now + 1.hour)
      expect(user.reload.season_review_seen_at).to eq(now + 1.hour)
    end
  end

  describe '.open_year? and .linked_year' do
    it 'opens this year and the year before only' do
      expect((2023..2028).select { |year| described_class.open_year?(year) }).to eq([2025, 2026])
      expect(described_class.open_year?(0)).to be(false)
    end

    it 'links last year in January and February only with a catch dated last year' do
      travel_to(Time.utc(2027, 2, 28, 23, 59))
      expect(described_class.linked_year(user)).to eq(2027)

      log(when_caught: Time.utc(2027, 1, 1))
      expect(described_class.linked_year(user)).to eq(2027)

      log(when_caught: Time.utc(2026, 12, 31, 23, 59))
      expect(described_class.linked_year(user)).to eq(2026)

      travel_to(Time.utc(2027, 3, 1))
      expect(described_class.linked_year(user)).to eq(2027)
    end

    it "links last year by the catch's own day" do
      travel_to(Time.utc(2027, 1, 5))
      log(when_caught: Time.utc(2026, 12, 31, 19), caught_at_zone: 'Pacific/Auckland')
      expect(described_class.linked_year(user)).to eq(2027)

      log(when_caught: Time.utc(2027, 1, 1, 2), caught_at_zone: 'America/Chicago')
      expect(described_class.linked_year(user)).to eq(2026)
    end

    it 'asks nothing from March on' do
      user
      expect(count_queries { described_class.linked_year(user) }).to eq(0)
    end
  end
end
