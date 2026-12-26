# frozen_string_literal: true

require 'rails_helper'

# The before/after bookkeeping CatchesController does around a save or a
# delete (S2F-150): which catches changed PB status, and the notice line.
RSpec.describe PersonalBests::Change do
  include ActiveSupport::Testing::TimeHelpers
  include QueryCounter

  let(:user) { create(:user) }
  let(:crappie) { create(:fish, name: 'Black Crappie') }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }

  around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

  def log(fish: crappie, length: nil, weight: nil, at: 1.day.ago, owner: user)
    create(:catch, user: owner, fish: fish, length: length, weight: weight, caught_at: at)
  end

  def around_save(fish_ids)
    change = described_class.new(user, fish_ids)
    change.capture_before
    yield
    change.capture_after
    change
  end

  it 'announces a new PB and moves the chip from the old one' do
    log(length: 9)
    old = log(length: 12, at: Time.zone.local(2026, 3, 2))
    new_catch = user.catches.build(fish: crappie, length: 15, caught_at: 1.hour.ago)

    change = around_save([crappie.id]) { new_catch.save! }

    expect(change.announcement(new_catch)).to eq('New personal best Black Crappie: 15 in (was 12 in, March 2026).')
    expect(change.changed_catches(except: new_catch)).to eq([old])
    expect(change.pb?(new_catch)).to be(true)
    expect(change.pb?(old)).to be(false)
  end

  it 'says nothing and changes nothing for a smaller catch' do
    log(length: 12)
    log(length: 15)
    small = user.catches.build(fish: crappie, length: 10, caught_at: 1.hour.ago)

    change = around_save([crappie.id]) { small.save! }

    expect(change.announcement(small)).to be_nil
    expect(change.changed_catches(except: small)).to eq([])
  end

  it 'gives the chip to the first catch when a second measured one arrives, with no line' do
    first = log(length: 12)
    second = user.catches.build(fish: crappie, length: 10, caught_at: 1.hour.ago)

    change = around_save([crappie.id]) { second.save! }

    expect(change.announcement(second)).to be_nil
    expect(change.changed_catches(except: second)).to eq([first])
  end

  it 'moves the chip off a species the catch left, with no line' do
    first = log(length: 12)
    moved = log(length: 20)

    change = around_save([crappie.id, bass.id]) { moved.update!(fish: bass) }

    expect(change.announcement(moved)).to be_nil
    expect(change.changed_catches(except: moved)).to eq([])
    expect(change.pb?(first)).to be(false)
    expect(change.pb?(moved)).to be(false)
  end

  it 'gives the chip to the runner-up when the PB is deleted' do
    log(length: 8)
    runner_up = log(length: 12)
    best = log(length: 15)

    change = around_save([crappie.id]) { best.destroy! }

    expect(change.changed_catches(except: best)).to eq([runner_up])
    expect(change.pb?(runner_up)).to be(true)
  end

  # The controller asks before the stream does (S2F-162).
  it 'loads the changed cards once, until the next capture' do
    old = log(length: 12)
    best = log(length: 10)
    change = around_save([crappie.id]) { best.update!(length: 15) }

    first = nil
    expect(count_queries { first = change.changed_catches(except: best) }).to be_positive
    expect(first).to eq([old])
    expect(count_queries { expect(change.changed_catches(except: best)).to eq([old]) }).to eq(0)
    # Another `except` is another list.
    expect(change.changed_catches).to eq([old, best])

    best.update!(length: 9)
    change.capture_after
    expect(change.changed_catches(except: best)).to eq([])
  end

  # S2F-154: the notice and the chip follow the mixed-measures rule.
  describe 'mixed measures' do
    it 'names both measures when a heavier fish of the same length takes the chip' do
      log(fish: bass, length: 18)
      old = log(fish: bass, length: 22, weight: 6, at: Time.zone.local(2026, 12, 2))
      heavier = user.catches.build(fish: bass, length: 22, weight: 7, caught_at: 1.hour.ago)

      change = around_save([bass.id]) { heavier.save! }

      expect(change.announcement(heavier))
        .to eq('New personal best Largemouth Bass: 22 in, 7 lb (was 22 in, 6 lb, December 2026).')
      expect(change.changed_catches(except: heavier)).to eq([old])
    end

    it 'a length-only catch after a weight-only best: no line, the chip goes to the weighed catch' do
      weighed = log(weight: 5)
      long = user.catches.build(fish: crappie, length: 9, caught_at: 1.hour.ago)

      change = around_save([crappie.id]) { long.save! }

      expect(change.announcement(long)).to be_nil
      expect(change.pb?(long)).to be(false)
      expect(change.changed_catches(except: long)).to eq([weighed])
    end

    it 'deleting the weight-only best moves the chip back to the longest catch, with no line' do
      weighed = log(weight: 5)
      log(length: 20, weight: 4)
      longest = log(length: 25)

      change = around_save([crappie.id]) { weighed.destroy! }

      expect(change.announcement(longest)).to be_nil
      expect(change.changed_catches(except: weighed)).to eq([longest])
    end
  end

  it 'ignores a nil species and repeats' do
    change = described_class.new(user, [nil, crappie.id, crappie.id])
    change.capture_before
    change.capture_after

    expect(change.changed_catches).to eq([])
  end

  describe '.start' do
    it 'takes the before for the given species when personal_bests is on' do
      log(length: 12)
      log(length: 15)

      change = described_class.start(user, crappie.id, crappie.id.to_s)
      log(length: 20)

      expect(change.notice('Saved.', user.catches.order(:id).last))
        .to eq('Saved. New personal best Black Crappie: 20 in (was 15 in, December 2026).')
    end

    it 'counts only plain digits from the form as species ids' do
      log(length: 12)
      log(length: 15)
      junk = ["#{crappie.id}x", 'abc', '', { 'id' => crappie.id.to_s }, nil]

      change = described_class.start(user, *junk)
      log(length: 20)

      expect(change.notice('Saved.', user.catches.order(:id).last)).to eq('Saved.')
    end

    it 'is nil with personal_bests off for the saver' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, user).and_return(false)

      expect(described_class.start(user, crappie.id)).to be_nil
    end
  end

  it 'notice keeps the text alone when nothing changed' do
    log(length: 12)
    change = described_class.start(user, crappie.id)

    expect(change.notice('Catch was successfully deleted.', log(length: 5))).to eq('Catch was successfully deleted.')
  end

  it 'says nothing when the species has no measured catch left after the save' do
    only = log(length: 12)
    unmeasured = log
    change = described_class.start(user, crappie.id)
    only.update!(length: nil)

    expect(change.notice('Saved.', unmeasured)).to eq('Saved.')
  end

  it 'answers no PB and no line before capture_after' do
    record = log(length: 12)
    change = described_class.new(user, [crappie.id])

    expect(change.pb?(record)).to be(false)
    expect(change.announcement(record)).to be_nil
    expect(change.changed_catches).to eq([])
  end
end
