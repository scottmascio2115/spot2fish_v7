# frozen_string_literal: true

require 'rails_helper'

# The job re-checks that the record still stands, then claims the previous
# holder's once-a-day cap with one conditional UPDATE before delivering.
# Delivery itself is a no-op here (S2F-033/034 fill it); the specs spy on it.
RSpec.describe TrophyBeatenNoticeJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  let(:fish) { create(:fish) }
  # Ids well clear of any catch id, so code that passed a Catch where a User
  # belongs (Block.between?, the flag) could not pass by coincidence.
  let(:holder_angler) { create(:user, id: User.maximum(:id).to_i + 100_000) }
  let(:challenger) { create(:user, id: User.maximum(:id).to_i + 200_000) }
  let!(:a_catch) { catch_for(holder_angler, length: 20) }
  let!(:b_catch) { catch_for(challenger, length: 25) }
  let(:trophy) { Trophy.find_by!(fish: fish, category: :length) }

  around { |example| freeze_time { example.run } }

  # A job that hits an error is dropped and reported (ApplicationJob); the
  # "nothing to do" paths below must return quietly instead.
  before { allow(Sentry).to receive(:capture_exception) }

  def catch_for(user, length:, species: fish)
    create(:catch, :public, :with_photo, user: user, fish: species, length: length, weight: nil)
  end

  # Runs one job and returns how many times it delivered.
  def run_job(trophy_id = trophy.id, previous_catch_id = a_catch.id)
    job = described_class.new(trophy_id, previous_catch_id)
    deliveries = 0
    allow(job).to receive(:deliver) { deliveries += 1 }
    job.perform_now
    deliveries
  end

  def notified_at
    holder_angler.reload.trophy_beaten_notified_at
  end

  it 'delivers the notice to the previous holder and claims the cap' do
    job = described_class.new(trophy.id, a_catch.id)
    allow(job).to receive(:deliver)

    job.perform_now

    expect(job).to have_received(:deliver).with(holder_angler, trophy, a_catch).once
    expect(notified_at).to eq(Time.current)
    expect(challenger.reload.trophy_beaten_notified_at).to be_nil
  end

  it 'claims the cap but sends nothing until a delivery channel is added (S2F-033/034)' do
    clear_enqueued_jobs # photo moderation and the notice itself, from the setup

    expect { described_class.perform_now(trophy.id, a_catch.id) }
      .not_to(change { ActionMailer::Base.deliveries.size })

    expect(enqueued_jobs).to be_empty
    expect(notified_at).to eq(Time.current)
    expect(Sentry).not_to have_received(:capture_exception)
  end

  it 'delivers at most one notice per member per 24 hours' do
    expect(run_job).to eq(1)
    first_claim = notified_at

    # Another species, another record of the same member, within the day.
    other_fish = create(:fish)
    other_previous = catch_for(holder_angler, length: 10, species: other_fish)
    catch_for(challenger, length: 12, species: other_fish)
    other_trophy = Trophy.find_by!(fish: other_fish, category: :length)

    travel(24.hours - 1.second)
    expect(run_job(other_trophy.id, other_previous.id)).to eq(0)
    expect(notified_at).to eq(first_claim)

    travel(1.second)
    expect(run_job(other_trophy.id, other_previous.id)).to eq(1)
    expect(notified_at).to eq(Time.current)
  end

  it 'two concurrent jobs deliver once' do
    # Both jobs pass every check before either claims the cap: the claim is
    # the only thing standing between them.
    barrier = Concurrent::CyclicBarrier.new(2)
    allow(FeatureFlag).to receive(:enabled?).and_wrap_original do |original, *args, **kwargs|
      barrier.wait(5) if args.first == :trophy_beaten_notice
      original.call(*args, **kwargs)
    end
    deliveries = Concurrent::AtomicFixnum.new
    jobs = Array.new(2) { described_class.new(trophy.id, a_catch.id) }
    jobs.each { |job| allow(job).to receive(:deliver) { deliveries.increment } }

    jobs.map { |job| Thread.new { job.perform_now } }.each(&:join)

    expect(deliveries.value).to eq(1)
    expect(notified_at).to eq(Time.current)
  end

  describe 'does nothing when the record no longer stands' do
    def expect_nothing_delivered(trophy_id = trophy.id, previous_catch_id = a_catch.id)
      expect(run_job(trophy_id, previous_catch_id)).to eq(0)
      expect(notified_at).to be_nil
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it 'the trophy is gone' do
      trophy_id = trophy.id
      trophy.revoke!

      expect_nothing_delivered(trophy_id)
    end

    it 'the previous holder\'s catch is gone' do
      trophy_id = trophy.id
      a_catch.destroy!

      expect_nothing_delivered(trophy_id)
    end

    it 'the previous holder took the record back' do
      b_catch.update!(public: false)
      expect(trophy.catch).to eq(a_catch)

      expect_nothing_delivered
    end

    it 'the record is now held by another catch of the previous holder' do
      catch_for(holder_angler, length: 30)

      expect_nothing_delivered
    end

    it 'the record is now held by a catch that does not beat the previous holder\'s' do
      a_catch.update!(public: false)
      b_catch.update!(public: false)
      catch_for(create(:user), length: 20)
      a_catch.update_column(:public, true)

      expect_nothing_delivered
    end

    it 'the previous holder\'s catch no longer has the measurement' do
      a_catch.update!(length: nil)

      expect_nothing_delivered
    end

    it 'the trophy is under review' do
      create(:report, reportable: trophy, user: create(:user))

      expect_nothing_delivered
    end

    it 'the challenger\'s catch got a moderation report before the job ran' do
      create(:report, reportable: b_catch, user: create(:user, :admin), reason: 'Auto-flagged (image): unsafe')

      expect_nothing_delivered
    end

    it 'the challenger\'s catch is under review but still holds the record' do
      # No other catch can take it, so the row stays parked on the challenger.
      a_catch.update!(public: false)
      create(:report, reportable: b_catch, user: create(:user, :admin))
      a_catch.update_column(:public, true)
      expect(trophy.catch).to eq(b_catch)

      expect_nothing_delivered
    end

    it 'the two anglers blocked each other since' do
      Block.create!(blocker: challenger, blocked: holder_angler)

      expect_nothing_delivered
    end

    it 'the flag is off for the previous holder' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, holder_angler).and_return(false)

      expect_nothing_delivered
    end
  end

  it 'waits 15 minutes, past photo moderation and its retries' do
    expect(described_class::DELAY).to eq(15.minutes)
  end

  it 'carries ids only and runs on the default queue' do
    expect(described_class.new(trophy.id, a_catch.id).arguments).to eq([trophy.id, a_catch.id])
    expect(described_class.new.queue_name).to eq('default')
  end
end
