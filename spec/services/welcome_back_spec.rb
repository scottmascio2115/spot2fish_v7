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
