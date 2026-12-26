# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Trip, type: :model do
  describe '#ordered_spots' do
    include QueryCounter

    let(:owner) { create(:user) }

    it "#ordered_spots returns the trip's spots by name, ties by id" do
      alpha, bravo, charlie, twin = %w[Alpha Bravo Charlie Alpha].map do |name|
        create(:spot, users: [owner], name: name)
      end
      trip = create(:trip, users: [owner], creator: owner)
      # Added in an order that is neither name nor id order.
      [charlie, twin, bravo, alpha].each { |spot| trip.spots << spot }

      expect(trip.reload.ordered_spots.to_a).to eq([alpha, twin, bravo, charlie])
    end

    it 'is empty for a trip without spots' do
      expect(create(:trip).ordered_spots).to be_empty
    end

    it 'loads the spots in one query' do
      trip = create(:trip, users: [owner], creator: owner)
      2.times { trip.spots << create(:spot, users: [owner]) }
      trip.reload

      expect(count_queries { trip.ordered_spots.to_a }).to eq(1)
    end
  end

  describe '#deletable_by?' do
    let(:creator) { create(:user) }
    let(:member) { create(:user) }

    it 'is true only for the creator once a creator is recorded' do
      trip = create(:trip, users: [creator, member], creator: creator)

      expect(trip.deletable_by?(creator)).to be(true)
      expect(trip.deletable_by?(member)).to be(false)
      expect(trip.deletable_by?(create(:user))).to be(false)
      expect(trip.deletable_by?(nil)).to be(false)
    end

    it 'falls back to any member while the creator is unknown' do
      trip = create(:trip, users: [creator, member], creator: nil)

      expect(trip.deletable_by?(creator)).to be(true)
      expect(trip.deletable_by?(member)).to be(true)
      expect(trip.deletable_by?(create(:user))).to be(false)
    end

    it 'falls back to any member when the creator account is deleted' do
      trip = create(:trip, users: [creator, member], creator: creator)
      creator.destroy

      expect(trip.reload.creator_id).to be_nil
      expect(trip.deletable_by?(member)).to be(true)
    end
  end

  # Trip invites were switched off and their jobs and mailer deleted (S2F-071):
  # nothing about creating a trip can turn a typed address into an account.
  it 'creating a trip queues no job' do
    expect { create(:trip) }.not_to have_enqueued_job
  end

  it 'has no trip-invite switch, jobs or mailer' do
    %w[TripSummaryKickoffJob AddUserToTrip TripSummaryMailer].each do |name|
      expect(Object.const_defined?(name)).to be(false), "#{name} is still defined"
    end
    expect(Trip.const_defined?(:INVITES_ENABLED, false)).to be(false)
    # Rails adds an autosave after_create callback for every association; none is the app's own.
    own_after_create = Trip._create_callbacks.select { |callback| callback.kind == :after }
                           .reject { |callback| callback.filter.to_s.start_with?('autosave_associated_records_for_') }
    expect(own_after_create).to be_empty
  end

  # The old Emails field's addresses (S2F-072): no model reads or writes them any
  # more. Rows are inserted with raw SQL, the way they were left behind.
  describe 'stored invite emails' do
    let(:connection) { ActiveRecord::Base.connection }

    def store_invite_email(trip, email)
      connection.execute(ActiveRecord::Base.sanitize_sql(
                           ['INSERT INTO trip_emails (trip_id, email, created_at, updated_at) ' \
                            'VALUES (?, ?, now(), now())', trip.id, email]
                         ))
    end

    def stored_invite_emails
      connection.select_rows('SELECT trip_id, email FROM trip_emails ORDER BY email')
    end

    it 'has no trip_emails association or emails accessor' do
      expect(described_class.reflect_on_association(:trip_emails)).to be_nil
      expect(described_class.new.respond_to?(:emails)).to be(false)
      expect(described_class.new.respond_to?(:emails=)).to be(false)
      expect(Object.const_defined?(:TripEmail)).to be(false)
    end

    it 'removes only its own stored invite emails when destroyed' do
      trip = create(:trip)
      other = create(:trip)
      store_invite_email(trip, 'a@example.test')
      store_invite_email(trip, 'b@example.test')
      store_invite_email(other, 'c@example.test')

      trip.destroy!

      expect(described_class.exists?(trip.id)).to be(false)
      expect(stored_invite_emails).to eq([[other.id, 'c@example.test']])
    end

    it 'destroys a trip that has no stored invite emails' do
      trip = create(:trip)
      store_invite_email(create(:trip), 'c@example.test')

      expect { trip.destroy! }.to change(described_class, :count).by(-1)
      expect(stored_invite_emails.size).to eq(1)
    end

    # What S2F-074 leaves behind, and what a rollback to this release finds.
    # The DROP runs inside the example's transaction, so it is rolled back.
    it 'destroys a trip when the trip_emails table is gone' do
      trip = create(:trip)
      connection.execute('DROP TABLE trip_emails')

      expect { trip.destroy! }.not_to raise_error
      expect(described_class.exists?(trip.id)).to be(false)
    end

    # S2F-072 QA: a schema cache that still lists trip_emails (a dyno booted
    # before S2F-074's release phase dropped it) must not make destroy query it.
    it 'destroys a trip when the schema cache still lists the dropped trip_emails table' do
      trip = create(:trip)
      expect(connection.schema_cache.data_source_exists?('trip_emails')).to be(true)
      connection.execute('DROP TABLE trip_emails')

      expect { trip.destroy! }.not_to raise_error
      expect(described_class.exists?(trip.id)).to be(false)
    end

    # S2F-072 QA: the rows are removed in the destroy's transaction, so a
    # destroy that rolls back leaves them in place.
    it 'keeps its stored invite emails when the destroy is rolled back' do
      trip = create(:trip)
      store_invite_email(trip, 'a@example.test')

      described_class.transaction do
        trip.destroy!
        raise ActiveRecord::Rollback
      end

      expect(described_class.exists?(trip.id)).to be(true)
      expect(stored_invite_emails).to eq([[trip.id, 'a@example.test']])
    end
  end
end
