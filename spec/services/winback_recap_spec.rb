# frozen_string_literal: true

require 'rails_helper'

# S2F-012: the per-member data in the win-back recap, read only from the
# member's own logbook.
RSpec.describe WinbackRecap do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 13, 12) }
  let(:user) { create(:user) }

  def recap = described_class.new(user, now: now)

  def catch_with(length:, weight:, caught_at:, owner: user)
    create(:catch, :spotless, user: owner, length: length, weight: weight, caught_at: caught_at)
  end

  around { |example| travel_to(now) { example.run } }

  it "gives the best catch in the catch's own zone" do
    create(:catch, :spotless, user: user, caught_at: Time.utc(2026, 6, 1, 0, 30), caught_at_zone: 'America/New_York')

    expect(recap.best_catch.local_caught_at.to_date).to eq(Date.new(2026, 5, 31))
  end

  it 'reads the logbook in a handful of queries, however often the email asks' do
    spot = create(:spot, users: [user])
    create(:catch, user: user, spot: spot, length: 20.0)
    create(:trip, users: [user], creator: user, start_date: now - 3.days, end_date: now - 2.days)
    logbook = recap
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }

    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
      2.times do
        logbook.spots_count
        logbook.best_catch.fish.name
        logbook.measurements
        logbook.best_catch_spot_name
        logbook.last_trip
      end
    end

    expect(queries.size).to be <= 6
  end

  describe '#best_catch' do
    it 'best catch puts missing length and weight last' do
      measured = catch_with(length: 24.0, weight: nil, caught_at: now - 30.days)
      catch_with(length: nil, weight: 9.0, caught_at: now - 1.day)
      expect(recap.best_catch).to eq(measured)

      weighed = catch_with(length: 30.0, weight: 4.0, caught_at: now - 40.days)
      catch_with(length: 30.0, weight: nil, caught_at: now - 2.days)
      expect(recap.best_catch).to eq(weighed)
    end

    it 'with every length and weight missing, takes the latest caught_at' do
      catch_with(length: nil, weight: nil, caught_at: now - 9.days)
      latest = catch_with(length: nil, weight: nil, caught_at: now - 3.days)
      catch_with(length: nil, weight: nil, caught_at: now - 6.days)

      expect(recap.best_catch).to eq(latest)
    end

    it 'prefers the greater length, then the greater weight' do
      catch_with(length: 20.0, weight: 8.0, caught_at: now - 1.day)
      longest = catch_with(length: 22.0, weight: 1.0, caught_at: now - 50.days)
      expect(recap.best_catch).to eq(longest)

      heavier = catch_with(length: 22.0, weight: 3.0, caught_at: now - 60.days)
      expect(recap.best_catch).to eq(heavier)
    end

    it 'breaks a full tie by the newer record' do
      first = catch_with(length: 22.0, weight: 3.0, caught_at: now - 5.days)
      second = catch_with(length: 22.0, weight: 3.0, caught_at: now - 5.days)

      expect(recap.best_catch).to eq(second)
      expect(second.id).to be > first.id
    end

    it 'counts private catches and never another member\'s' do
      mine = catch_with(length: 10.0, weight: 1.0, caught_at: now - 5.days)
      catch_with(length: 50.0, weight: 30.0, caught_at: now - 5.days, owner: create(:user))

      expect(mine.public).to be(false)
      expect(recap.best_catch).to eq(mine)
    end

    it 'is nil with no catches' do
      expect(recap.best_catch).to be_nil
    end
  end

  describe '#measurements' do
    it 'formats as the catch card does, leaving out a missing part' do
      catch_with(length: 24.0, weight: 2.5, caught_at: now - 1.day)
      expect(recap.measurements).to eq('2.5 lb · 24.0 in')
    end

    it 'shows the length alone' do
      catch_with(length: 24.0, weight: nil, caught_at: now - 1.day)
      expect(recap.measurements).to eq('24.0 in')
    end

    it 'shows the weight alone' do
      catch_with(length: nil, weight: 2.5, caught_at: now - 1.day)
      expect(recap.measurements).to eq('2.5 lb')
    end

    it 'is nil with neither, or no catch' do
      expect(recap.measurements).to be_nil
      catch_with(length: nil, weight: nil, caught_at: now - 1.day)
      expect(recap.measurements).to be_nil
    end
  end

  describe '#spots_count' do
    it 'counts the member\'s saved spots that are not soft-deleted' do
      2.times { create(:spot, users: [user]) }
      create(:spot, users: [user], deleted_at: now - 1.day)
      create(:spot, users: [create(:user)])

      expect(recap.spots_count).to eq(2)
    end
  end

  describe '#last_trip' do
    it 'is the member\'s trip with the latest start that has begun' do
      create(:trip, users: [user], creator: user, start_date: now - 20.days, end_date: now - 19.days)
      started = create(:trip, users: [user], creator: user, start_date: now - 2.days, end_date: now + 2.days)
      create(:trip, users: [user], creator: user, start_date: now + 1.day, end_date: now + 3.days)
      create(:trip, users: [create(:user)], start_date: now - 1.day, end_date: now)

      expect(recap.last_trip).to eq(started)
    end

    it 'counts a trip starting exactly now' do
      today = create(:trip, users: [user], creator: user, start_date: now, end_date: now + 1.day)

      expect(recap.last_trip).to eq(today)
    end

    it 'is nil without a started trip' do
      create(:trip, users: [user], creator: user, start_date: now + 1.day, end_date: now + 3.days)

      expect(recap.last_trip).to be_nil
    end

    # Privacy: a trip another member created and invited this member to has a
    # name the member did not write, so the recap never prints it.
    it 'skips a later trip another member created and invited the member to' do
      other = create(:user)
      own = create(:trip, users: [user], creator: user, start_date: now - 10.days, end_date: now - 9.days)
      create(:trip, users: [other, user], creator: other, start_date: now - 2.days, end_date: now - 1.day)

      expect(recap.last_trip).to eq(own)
    end

    it 'is nil when the only started trips were created by someone else or have no recorded creator' do
      create(:trip, users: [create(:user), user], creator: create(:user), start_date: now - 2.days, end_date: now)
      create(:trip, users: [user], creator: nil, start_date: now - 3.days, end_date: now)

      expect(recap.last_trip).to be_nil
    end
  end

  describe '#best_catch_spot_name' do
    it 'names the best catch\'s spot when the member owns it' do
      spot = create(:spot, users: [user], name: 'cedar cove')
      create(:catch, user: user, spot: spot, length: 20.0)

      expect(recap.best_catch_spot_name).to eq('cedar cove')
    end

    it 'is nil when the spot is soft-deleted' do
      spot = create(:spot, users: [user], deleted_at: now - 1.day)
      create(:catch, user: user, spot: spot, length: 20.0)

      expect(recap.best_catch_spot_name).to be_nil
    end

    it 'is nil when the member does not own the spot' do
      spot = create(:spot, :public, users: [create(:user)])
      create(:catch, user: user, spot: spot, length: 20.0)

      expect(recap.best_catch_spot_name).to be_nil
    end

    it 'is nil for a catch without a spot, or no catch' do
      expect(recap.best_catch_spot_name).to be_nil
      catch_with(length: 20.0, weight: 1.0, caught_at: now - 1.day)
      expect(recap.best_catch_spot_name).to be_nil
    end
  end
end
