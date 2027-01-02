# frozen_string_literal: true

require 'rails_helper'

# "Your baits" (S2F-250): what each bait in one angler's own logbook has caught.
RSpec.describe MyBaits do
  include ActiveSupport::Testing::TimeHelpers
  include QueryCounter

  let(:user) { create(:user) }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }
  let(:gill) { create(:fish, name: 'bluegill') }
  let(:crappie) { create(:fish, name: 'Black Crappie') }
  let(:walleye) { create(:fish, name: 'Walleye') }

  around { |example| travel_to(Time.utc(2026, 11, 15, 12)) { example.run } }

  def at(month, day = 10, hour = 12, year: 2026) = Time.utc(year, month, day, hour)

  # A catch by `owner`; unmeasured and without a spot unless given.
  def log(bait = 'Worm', owner: user, on: at(6), **attributes)
    create(:catch, user: owner, caught_at: on, bait_used: bait,
                   fish: bass, spot: nil, length: nil, weight: nil, **attributes)
  end

  def my_baits = described_class.new(user)

  def labels = my_baits.rows.map(&:label)

  def row = my_baits.rows.sole

  it 'counts catches, species and spots per bait' do
    cove, bay = create_list(:spot, 2, users: [user])
    log('Senko', spot: cove, public: true)
    log('senko', spot: cove, fish: gill)
    log('Senko', spot: bay)
    log('Senko')
    log('Worm', fish: gill)
    log('Senko', owner: create(:user), fish: walleye)

    expect(my_baits.rows).to match(
      [have_attributes(label: 'Senko', catch_count: 4, species_count: 2, spot_count: 2),
       have_attributes(label: 'Worm', catch_count: 1, species_count: 1, spot_count: 0)]
    )
    expect(my_baits.total).to eq(2)
  end

  it 'counts a spot that was deleted or left, and a catch under review' do
    left = create(:spot, users: [user, create(:user)])
    hidden = create(:spot, users: [user])
    [left, hidden].each { |spot| log(spot: spot) }
    left.user_spots.find_by!(user: user).destroy!
    hidden.update_columns(deleted_at: Time.current)
    create(:report, reportable: Catch.last)

    expect(row).to have_attributes(catch_count: 2, spot_count: 2)
  end

  it 'lists the top 3 species, ties by name' do
    [walleye, walleye, gill, bass, crappie].each { |fish| log(fish: fish) }

    expect(row.species_count).to eq(4)
    expect(row.top_species).to eq([['Walleye', 2], ['Black Crappie', 1], ['bluegill', 1]])
  end

  it 'orders baits by catches, ties by the folded text' do
    %w[Worm crankbait Jig jig Nightcrawler].each { |bait| log(bait) }

    expect(labels).to eq(%w[Jig Crankbait Nightcrawler Worm])
  end

  it 'joins capitals and spacing' do
    ['Green Senko', ' green  senko ', "GREEN\tSENKO"].each { |bait| log(bait) }

    expect(row).to have_attributes(label: 'Green senko', catch_count: 3)
  end

  it 'never joins two spellings' do
    ['jig n minnow', 'jig & minnow', 'jig and minnow', 'jig-n-minnow', 'jigs n minnow'].each { |bait| log(bait) }

    expect(labels).to contain_exactly('Jig n minnow', 'Jig & minnow', 'Jig and minnow', 'Jig-n-minnow',
                                      'Jigs n minnow')
  end

  it 'leaves out catches without a bait' do
    [nil, '', "  \t", 'Worm'].each { |bait| log(bait) }

    expect(row).to have_attributes(label: 'Worm', catch_count: 1)
    expect(my_baits.total).to eq(1)
  end

  it 'shows 50 baits and counts them all' do
    51.times { |i| log(format('Bait %02d', i)) }
    log('Bait 50')

    expect(labels.size).to eq(50)
    expect(labels.first(2)).to eq(['Bait 50', 'Bait 00'])
    expect(labels).not_to include('Bait 49')
    expect(my_baits.total).to eq(51)
  end

  describe 'best months' do
    it 'best months need 3 catches' do
      2.times { log(on: at(5)) }
      expect(row.best_months).to eq([])

      log(on: at(7))
      expect(row.best_months).to eq([5])
    end

    it 'a month with one catch is not a best month' do
      [5, 6, 7].each { |month| log(on: at(month)) }

      expect(row.best_months).to eq([])
    end

    it 'the best months are the two with the most catches, ties in calendar order' do
      { 9 => 2, 3 => 2, 7 => 3, 1 => 1 }.each { |month, count| count.times { log(on: at(month)) } }

      expect(row.best_months).to eq([7, 3])
    end

    it 'adds up a month over all years' do
      log(on: at(5, year: 2024))
      log(on: at(5, year: 2025))
      log(on: at(8))

      expect(row.best_months).to eq([5])
    end

    # 8 pm on May 31 in Chicago, 7 am on June 1 in Auckland.
    it 'a catch counts in the month its card shows, in its own zone' do
      2.times { log(on: at(6, 1, 1), caught_at_zone: 'America/Chicago') }
      log(on: at(5, 31, 19), caught_at_zone: 'Pacific/Auckland')
      expect(Catch.all.map { |record| record.local_caught_at.month }).to contain_exactly(5, 5, 6)

      expect(row.best_months).to eq([5])
    end
  end

  describe 'the biggest fish' do
    it "the biggest fish is PersonalBests.best_of over the bait's catches" do
      log(length: 30, weight: 2, fish: bass)
      longest = log(length: 31, fish: walleye)
      log('Jig', length: 40)
      log
      worms = -> { my_baits.rows.find { |bait| bait.label == 'Worm' } }

      expect(worms.call.biggest).to have_attributes(id: longest.id, name: 'Walleye', length: 31.0, weight: nil)

      # One weight-only catch makes weight rank, whatever the species.
      heaviest = log(weight: 3, fish: gill)
      expect(worms.call.biggest).to have_attributes(id: heaviest.id, name: 'bluegill', length: nil, weight: 3.0)
      expect(PersonalBests.best_of(user.catches.where(bait_used: 'Worm').to_a)).to eq(heaviest)
    end

    it 'no biggest fish without a length or weight' do
      3.times { log }

      expect(row.biggest).to be_nil
    end
  end

  it 'runs at most 2 queries however many catches and baits' do
    spots = create_list(:spot, 3, users: [user])
    fishes = [bass, gill, crappie, walleye]
    log_some = lambda do |count|
      count.times do |i|
        log("Bait #{i % 9}", fish: fishes[i % 4], spot: spots[i % 3], length: 10 + i, on: at((i % 12) + 1))
      end
    end
    queries = lambda do
      fresh = my_baits
      count_queries { 2.times { [fresh.total, fresh.any?, fresh.rows.map(&:to_h)] } }
    end

    log_some.call(5)
    expect(queries.call).to eq(2)
    log_some.call(40)
    expect(queries.call).to eq(2)
    expect(my_baits.total).to eq(9)
  end

  it 'answers empty without a bait, with one query' do
    log(nil)
    empty = my_baits

    expect(count_queries { expect(empty).to have_attributes(rows: [], total: 0, any?: false) }).to eq(1)
  end

  # S2F-251: for the admin My baits panel.
  describe '.mark_shown!' do
    let(:now) { Time.utc(2026, 11, 15, 12) }

    it 'mark_shown! leaves updated_at alone and runs one UPDATE' do
      user.update_columns(updated_at: at(1, 1))
      queries = sql_queries { described_class.mark_shown!(user) }

      expect(queries.sole).to start_with('UPDATE "users" SET "my_baits_seen_at"')
      expect(user.reload).to have_attributes(my_baits_seen_at: now, updated_at: at(1, 1))
    end

    it 'writes again from one hour on, not a second before' do
      user.update_columns(my_baits_seen_at: now)

      expect(count_queries { described_class.mark_shown!(user, now: now + 1.hour - 1.second) }).to eq(0)
      expect(user.reload.my_baits_seen_at).to eq(now)

      described_class.mark_shown!(user, now: now + 1.hour)
      expect(user.reload.my_baits_seen_at).to eq(now + 1.hour)
    end
  end
end
