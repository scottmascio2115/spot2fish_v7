# frozen_string_literal: true

require 'rails_helper'

# The before/after bookkeeping CatchesController does around a save or a
# delete (S2F-150): which catches changed PB status, and the notice line.
RSpec.describe PersonalBests::Change do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:crappie) { create(:fish, name: 'Black Crappie') }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }

  around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

  def log(fish: crappie, length: nil, weight: nil, at: 1.day.ago, owner: user)
    create(:catch, user: owner, fish: fish, length: length, weight: weight, caught_at: at)
  end

  def around_save(record, fish_ids)
    change = described_class.new(user, fish_ids)
    change.capture_before
    yield
    change.capture_after
    change
  end

  it 'announces a new PB and moves the chip from the old one' do
    old = log(length: 12, at: Time.zone.local(2026, 3, 2))
    new_catch = user.catches.build(fish: crappie, length: 15, caught_at: 1.hour.ago)

    change = around_save(new_catch, [crappie.id]) { new_catch.save! }

    expect(change.announcement(new_catch)).to eq('New personal best Black Crappie: 15 in (was 12 in, March 2026).')
    expect(change.changed_catches(except: new_catch)).to eq([old])
    expect(change.pb?(new_catch)).to be(true)
    expect(change.pb?(old)).to be(false)
  end

  it 'says nothing and changes nothing for a smaller catch' do
    log(length: 12)
    log(length: 15)
    small = user.catches.build(fish: crappie, length: 10, caught_at: 1.hour.ago)

    change = around_save(small, [crappie.id]) { small.save! }

    expect(change.announcement(small)).to be_nil
    expect(change.changed_catches(except: small)).to eq([])
  end

  it 'gives the chip to the first catch when a second measured one arrives, with no line' do
    first = log(length: 12)
    second = user.catches.build(fish: crappie, length: 10, caught_at: 1.hour.ago)

    change = around_save(second, [crappie.id]) { second.save! }

    expect(change.announcement(second)).to be_nil
    expect(change.changed_catches(except: second)).to eq([first])
  end

  it 'moves the chip off a species the catch left, with no line' do
    first = log(length: 12)
    moved = log(length: 20)

    change = around_save(moved, [crappie.id, bass.id]) { moved.update!(fish: bass) }

    expect(change.announcement(moved)).to be_nil
    expect(change.changed_catches(except: moved)).to eq([])
    expect(change.pb?(first)).to be(false)
    expect(change.pb?(moved)).to be(false)
  end

  it 'gives the chip to the runner-up when the PB is deleted' do
    log(length: 8)
    runner_up = log(length: 12)
    best = log(length: 15)

    change = around_save(best, [crappie.id]) { best.destroy! }

    expect(change.changed_catches(except: best)).to eq([runner_up])
    expect(change.pb?(runner_up)).to be(true)
  end

  it 'ignores a nil species and repeats' do
    change = described_class.new(user, [nil, crappie.id, crappie.id])
    change.capture_before
    change.capture_after

    expect(change.changed_catches).to eq([])
  end

  it 'answers no PB and no line before capture_after' do
    record = log(length: 12)
    change = described_class.new(user, [crappie.id])

    expect(change.pb?(record)).to be(false)
    expect(change.announcement(record)).to be_nil
    expect(change.changed_catches).to eq([])
  end
end
