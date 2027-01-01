# frozen_string_literal: true

require 'rails_helper'

# S2F-154: the notice line rules (design decision 4), M the ranking measure.
RSpec.describe PersonalBests::Announcement do
  let(:bass) { build(:fish, name: 'largemouth bass') }

  def fish(length: nil, weight: nil, at: Time.zone.local(2026, 12, 2, 12))
    build(:catch, fish: bass, length: length, weight: weight, caught_at: at)
  end

  def line(record, previous, by_weight: false) = described_class.new(record, previous, by_weight:).line

  it 'names M alone when it grew' do
    expect(line(fish(length: 15, weight: 1), fish(length: 12.5, weight: 9)))
      .to eq('New personal best Largemouth Bass: 15 in (was 12.5 in, December 2026).')
    expect(line(fish(weight: 2.4, length: 1), fish(weight: 2, length: 30), by_weight: true))
      .to eq('New personal best Largemouth Bass: 2.4 lb (was 2 lb, December 2026).')
  end

  it 'names M then O when M tied and O grew' do
    expect(line(fish(length: 22, weight: 7), fish(length: 22, weight: 6)))
      .to eq('New personal best Largemouth Bass: 22 in, 7 lb (was 22 in, 6 lb, December 2026).')
    expect(line(fish(weight: 5, length: 20), fish(weight: 5, length: 18), by_weight: true))
      .to eq('New personal best Largemouth Bass: 5 lb, 20 in (was 5 lb, 18 in, December 2026).')
  end

  it 'is a tie when M is equal and O is equal, smaller or missing on either side' do
    tie = 'Ties your personal best Largemouth Bass: 22 in.'
    expect(line(fish(length: 22, weight: 6), fish(length: 22, weight: 6))).to eq(tie)
    expect(line(fish(length: 22, weight: 6), fish(length: 22))).to eq(tie)
    expect(line(fish(length: 22), fish(length: 22, weight: 6))).to eq(tie)
  end

  it 'is nil when the previous best lacks M, the record lacks M or the record is short of it' do
    expect(line(fish(length: 9), fish(weight: 5))).to be_nil
    expect(line(fish(weight: 6), fish(length: 30, weight: 5))).to be_nil
    expect(line(fish(weight: 6, length: 9), fish(length: 30), by_weight: true)).to be_nil
    expect(line(fish(length: 12, weight: 9), fish(length: 15, weight: 1))).to be_nil
  end

  it "names the month in the catch's own zone" do
    previous = fish(length: 12, at: Time.utc(2026, 6, 1, 0, 30)) # May 31, 8:30 PM in New York
    previous.caught_at_zone = 'America/New_York'

    expect(line(fish(length: 15), previous)).to end_with('(was 12 in, May 2026).')
    previous.caught_at_zone = nil
    expect(line(fish(length: 15), previous)).to end_with('(was 12 in, June 2026).')
  end

  it 'never names a spot or anything but species, values and the month' do
    record = fish(length: 15)
    record.spot = build(:spot, name: 'Secret Cove')
    previous = fish(length: 12)
    previous.bait_used = 'Senko'

    expect(line(record, previous)).not_to include('Secret Cove', 'Senko')
  end
end
