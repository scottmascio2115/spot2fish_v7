# frozen_string_literal: true

require 'rails_helper'

RSpec.describe WelcomeBack do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 13, 12) }

  def log_catch(user, at:, caught_at: nil)
    create(:catch, :spotless, user: user, created_at: at, caught_at: caught_at || at)
  end

  def save_spot(user, at:)
    UserSpot.create!(user: user, spot: create(:spot), created_at: at)
  end

  def angler(signed_up: now - 1.year, **attrs)
    create(:user, created_at: signed_up, **attrs)
  end

  def welcome_back(user, at: Time.current)
    described_class.new(user.reload, now: at)
  end

  it 'is eligible after 30 quiet days, measured from the latest catch or saved spot' do
    travel_to now do
      user = angler
      log_catch(user, at: 31.days.ago)
      save_spot(user, at: 40.days.ago)

      service = welcome_back(user)
      expect(service.eligible?).to be(true)
      expect(service.since).to eq(31.days.ago)
    end
  end

  it 'measures from the latest saved spot when it is newer than the latest catch' do
    travel_to now do
      user = angler
      log_catch(user, at: 50.days.ago)
      save_spot(user, at: 35.days.ago)

      service = welcome_back(user)
      expect(service.since).to eq(35.days.ago)
      expect(service.eligible?).to be(true)
    end
  end

  it 'is eligible exactly 30 days after the last activity' do
    travel_to now do
      user = angler
      log_catch(user, at: 30.days.ago)

      expect(welcome_back(user).eligible?).to be(true)
      expect(welcome_back(user, at: now - 1.second).eligible?).to be(false)
    end
  end

  it 'is not eligible while the angler logged a catch or saved a spot in the last 30 days' do
    travel_to now do
      recent_catch = angler
      log_catch(recent_catch, at: 29.days.ago)
      expect(welcome_back(recent_catch).eligible?).to be(false)

      recent_save = angler
      log_catch(recent_save, at: 90.days.ago)
      save_spot(recent_save, at: 2.days.ago)
      expect(welcome_back(recent_save).eligible?).to be(false)

      backdated = angler
      log_catch(backdated, at: 1.day.ago, caught_at: 200.days.ago)
      expect(welcome_back(backdated).since).to eq(1.day.ago)
      expect(welcome_back(backdated).eligible?).to be(false)
    end
  end

  # S2F-092: a bite report counts as activity. The spot is someone else's
  # public one, so the report brings no save with it.
  it 'a recent bite report means not lapsed' do
    travel_to now do
      user = angler
      log_catch(user, at: 90.days.ago)
      create(:spot_report, user: user, spot: create(:spot, :public), created_at: 3.days.ago)

      service = welcome_back(user)
      expect(service.since).to eq(3.days.ago)
      expect(service.eligible?).to be(false)

      reporter_only = angler
      create(:spot_report, user: reporter_only, spot: create(:spot, :public), created_at: 29.days.ago)
      expect(welcome_back(reporter_only).eligible?).to be(false)
      expect(welcome_back(reporter_only, at: now + 1.day).eligible?).to be(true)
    end
  end

  it 'is shown once per return and becomes eligible again after a new lapse' do
    # Created under the frozen clock: a wall-clock updated_at would be later than `now`.
    user = travel_to(now) { angler }
    travel_to now do
      log_catch(user, at: 31.days.ago)
      service = welcome_back(user)
      expect(service.eligible?).to be(true)

      # Page views move sign-in tracking and touch the row; neither is activity.
      user.update!(current_sign_in_at: Time.current, last_sign_in_at: Time.current, sign_in_count: 5)
      user.touch
      service.mark_seen!

      expect(user.reload.welcome_back_seen_at).to eq(now)
      expect(AnglerActivity.last_active_at(user)).to eq(31.days.ago)
      expect(welcome_back(user).eligible?).to be(false)
      expect(welcome_back(user, at: now + 60.days).eligible?).to be(false)
    end

    travel_to now + 2.days do
      log_catch(user, at: Time.current)
      expect(welcome_back(user).eligible?).to be(false)
    end

    travel_to now + 33.days do
      service = welcome_back(user)
      expect(service.since).to eq(now + 2.days)
      expect(service.eligible?).to be(true)
    end
  end

  it 'mark_seen! skips callbacks and leaves updated_at alone' do
    travel_to now do
      user = angler
      log_catch(user, at: 40.days.ago)
      before = user.reload.updated_at

      travel 1.hour
      welcome_back(user).mark_seen!

      expect(user.reload.updated_at).to eq(before)
      expect(user.welcome_back_seen_at).to eq(now + 1.hour)
    end
  end

  it 'records the injected time and stays welcomed when the welcome is at the same instant as the latest activity' do
    travel_to now do
      user = angler
      log_catch(user, at: 40.days.ago)

      welcome_back(user, at: now + 5.days).mark_seen!
      expect(user.reload.welcome_back_seen_at).to eq(now + 5.days)

      user.update_column(:welcome_back_seen_at, 40.days.ago)
      expect(welcome_back(user).eligible?).to be(false)
    end
  end

  it 'uses the sign-up time for an angler who never logged anything' do
    travel_to now do
      user = angler(signed_up: 30.days.ago)
      expect(welcome_back(user).since).to eq(30.days.ago)
      expect(welcome_back(user).eligible?).to be(true)

      newer = angler(signed_up: 29.days.ago)
      expect(welcome_back(newer).since).to eq(29.days.ago)
      expect(welcome_back(newer).eligible?).to be(false)
    end
  end

  it 'never welcomes smoke-test accounts back' do
    travel_to now do
      smoke = angler(smoke_test: true)
      log_catch(smoke, at: 90.days.ago)

      expect(welcome_back(smoke).since).to eq(90.days.ago)
      expect(welcome_back(smoke).eligible?).to be(false)
    end
  end

  it 'counts official accounts (the founder included) like anyone else' do
    travel_to now do
      [angler(official: true), create(:user, :founder, created_at: 1.year.ago)].each do |user|
        log_catch(user, at: 45.days.ago)
        expect(welcome_back(user).eligible?).to be(true)
      end
    end
  end

  it 'existing users start with no welcome_back_seen_at' do
    column = User.columns_hash.fetch('welcome_back_seen_at')
    expect([column.type, column.null, column.default]).to eq([:datetime, true, nil])

    # A row written without the column (as every pre-migration row was) reads NULL.
    row = { email: 'existing@example.com', encrypted_password: 'x', created_at: now, updated_at: now }
    id = User.insert(row, returning: :id).rows.first.first
    expect(User.find(id).welcome_back_seen_at).to be_nil
  end

  describe 'crew counts' do
    include QueryCounter

    # The viewer went quiet 40 days ago, so `since` is now - 40 days.
    def viewer
      @viewer ||= angler.tap { |user| log_catch(user, at: 40.days.ago) }
    end

    def crew_member(**attrs)
      angler(**attrs).tap { |member| viewer.follow(member) }
    end

    def public_catch(user, at:)
      create(:catch, :spotless, :public, user: user, created_at: at, caught_at: at)
    end

    def save(user, spot, at:)
      UserSpot.create!(user: user, spot: spot, created_at: at)
    end

    def report(record)
      create(:report, reportable: record)
    end

    # A fresh User each time: `reload` keeps the memoized block ids.
    def crew_service
      described_class.new(User.find(viewer.id), now: Time.current)
    end

    it 'counts only public, unreported crew catches logged since the viewer was last active' do
      travel_to now do
        a = crew_member
        b = crew_member
        stranger = angler

        public_catch(a, at: 10.days.ago)
        public_catch(b, at: 1.day.ago)
        public_catch(b, at: now) # the window includes now
        log_catch(a, at: 5.days.ago) # private
        report(public_catch(b, at: 3.days.ago)) # under review
        public_catch(a, at: 40.days.ago) # exactly at since: before the window
        public_catch(a, at: 50.days.ago)
        public_catch(stranger, at: 2.days.ago) # not followed
        public_catch(viewer, at: 41.days.ago) # the viewer's own
        public_catch(a, at: now + 1.minute) # after now

        service = crew_service
        expect(service.since).to eq(40.days.ago)
        expect(service.crew_catch_count).to eq(3)
      end
    end

    it 'counts only public, listed crew spots saved since the viewer was last active' do
      travel_to now do
        a = crew_member
        b = crew_member
        stranger = angler

        both = create(:spot, :public)
        save(a, both, at: 5.days.ago)
        save(b, both, at: 4.days.ago) # saved by two crew members: counts once
        save(a, create(:spot, :public), at: now)
        save(a, create(:spot), at: 3.days.ago) # private
        save(b, create(:spot, :shared), at: 3.days.ago) # shared
        save(b, create(:spot, :public, deleted_at: 1.day.ago), at: 3.days.ago) # soft-deleted
        save(a, create(:spot, :public).tap { |spot| report(spot) }, at: 2.days.ago) # under review
        save(a, create(:spot, :public), at: 40.days.ago) # exactly at since
        save(b, create(:spot, :public, created_at: 1.day.ago), at: 60.days.ago) # saved before since
        save(stranger, create(:spot, :public), at: 2.days.ago) # not followed
        save(b, create(:spot, :public), at: now + 1.minute) # after now

        expect(crew_service.crew_spot_count).to eq(2)
      end
    end

    it 'leaves spots owned by smoke-test accounts out of the spot count' do
      travel_to now do
        a = crew_member
        smoke = crew_member(smoke_test: true)

        save(a, create(:spot, :public), at: 2.days.ago) # listed: counts
        save(smoke, create(:spot, :public), at: 2.days.ago) # saved by a smoke-test crew member
        smoke_owned = create(:spot, :public)
        save(angler(smoke_test: true), smoke_owned, at: 3.days.ago)
        save(a, smoke_owned, at: 1.day.ago) # a real crew member saved a smoke-owned spot

        expect(crew_service.crew_spot_count).to eq(1)
      end
    end

    it 'leaves catches by followed smoke-test accounts out of the catch count' do
      travel_to now do
        real = crew_member
        smoke = crew_member(smoke_test: true)
        public_catch(real, at: 2.days.ago)
        public_catch(smoke, at: 2.days.ago) # the feed never shows it, so the card must not count it

        expect(crew_service.crew_catch_count).to eq(1)
      end
    end

    it 'leaves official house accounts out of the crew' do
      travel_to now do
        house = crew_member(official: true)
        founder = create(:user, :founder, created_at: 1.year.ago).tap { |user| viewer.follow(user) }
        [house, founder].each do |account|
          public_catch(account, at: 2.days.ago)
          save(account, create(:spot, :public), at: 2.days.ago)
        end

        service = crew_service
        expect([service.crew_catch_count, service.crew_spot_count]).to eq([0, 0])
        # Only the crew lookups run: an empty crew never queries the content tables.
        empty = crew_service
        content_sql = sql_queries do
          empty.crew_catch_count
          empty.crew_spot_count
        end
        expect(content_sql.join).not_to match(/catches|spots/)

        real = crew_member
        public_catch(real, at: 2.days.ago)
        save(real, create(:spot, :public), at: 2.days.ago)

        service = crew_service
        expect([service.crew_catch_count, service.crew_spot_count]).to eq([1, 1])
      end
    end

    it 'counts crew items again once an admin dismisses their report' do
      travel_to now do
        member = crew_member
        allowed_catch = public_catch(member, at: 2.days.ago)
        allowed_spot = create(:spot, :public)
        save(member, allowed_spot, at: 2.days.ago)
        held_catch = public_catch(member, at: 2.days.ago)
        held_spot = create(:spot, :public)
        save(member, held_spot, at: 2.days.ago)

        [allowed_catch, allowed_spot].each { |record| report(record).dismissed! }
        [held_catch, held_spot].each { |record| report(record) }

        service = crew_service
        expect([service.crew_catch_count, service.crew_spot_count]).to eq([1, 1])
      end
    end

    it 'leaves blocked anglers out of both counts' do
      travel_to now do
        blocked = crew_member
        blocker = crew_member
        friend = crew_member
        [blocked, blocker, friend].each do |member|
          public_catch(member, at: 2.days.ago)
          save(member, create(:spot, :public), at: 2.days.ago)
        end
        # Inserted without callbacks, so the follow rows survive the blocks.
        Block.insert_all!([{ blocker_id: viewer.id, blocked_id: blocked.id },
                           { blocker_id: blocker.id, blocked_id: viewer.id }])
        expect(viewer.reload.following).to include(blocked, blocker)

        service = crew_service
        expect([service.crew_catch_count, service.crew_spot_count]).to eq([1, 1])
      end
    end

    it 'runs a constant number of queries regardless of crew size' do
      travel_to now do
        grow = lambda do |size|
          size.times do
            member = crew_member
            public_catch(member, at: 2.days.ago)
            save(member, create(:spot, :public), at: 2.days.ago)
          end
        end
        counted = lambda do
          service = crew_service
          result = nil
          queries = count_queries do
            result = [service.eligible?, service.crew_catch_count, service.crew_spot_count,
                      service.crew_catch_count, service.crew_spot_count]
          end
          [result, queries]
        end

        grow.call(2)
        small, small_queries = counted.call
        grow.call(18)
        large, large_queries = counted.call

        expect(small).to eq([true, 2, 2, 2, 2])
        expect(large).to eq([true, 20, 20, 20, 20])
        expect(small_queries).to be <= 6
        expect(large_queries).to eq(small_queries)
      end
    end
  end

  describe 'AnglerActivity.last_active_at' do
    it 'returns the latest catch or save for one user, or nil, in one query' do
      travel_to now do
        user = angler
        other = angler
        log_catch(user, at: 10.days.ago)
        save_spot(user, at: 12.days.ago)
        log_catch(other, at: 1.day.ago)

        queries = []
        callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
        result = ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
          AnglerActivity.last_active_at(user)
        end

        expect(result).to eq(10.days.ago)
        expect(queries.size).to eq(1)
        expect(AnglerActivity.last_active_at(angler)).to be_nil
      end
    end
  end
end
