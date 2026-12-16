# frozen_string_literal: true

require 'rails_helper'

# The job re-checks that the record still stands, then claims the previous
# holder's once-a-day cap with one conditional UPDATE before delivering.
# Most specs spy on `deliver`; 'the email (S2F-033)' runs it for real.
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

  describe 'the email (S2F-033)' do
    before { clear_enqueued_jobs } # photo moderation and the notice itself, from the setup

    it 'emails the previous holder, by record ids only, and claims the cap' do
      expect { described_class.perform_now(trophy.id, a_catch.id) }
        .to have_enqueued_mail(TrophyBeatenMailer, :record_beaten).with(holder_angler, trophy, a_catch).once

      expect(notified_at).to eq(Time.current)
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it 'sends no email to a member who opted out' do
      holder_angler.opt_out_of_email!(:trophy_beaten)

      expect { described_class.perform_now(trophy.id, a_catch.id) }.not_to have_enqueued_mail

      holder_angler.update_columns(email_opt_outs: [], email_enrolled: false)
      expect { described_class.perform_now(trophy.id, a_catch.id) }.not_to have_enqueued_mail
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it "an opted-out member's cap is not used" do
      holder_angler.opt_out_of_email!(:trophy_beaten)
      expect(run_job).to eq(0)
      expect(notified_at).to be_nil

      # Another type's opt-out does not stop this notice.
      holder_angler.update_columns(email_opt_outs: %w[winback])
      expect(run_job).to eq(1)
      expect(notified_at).to eq(Time.current)
    end

    it 'a member with all email off still uses the cap (the push, S2F-034, may go out)' do
      holder_angler.update_columns(email_enrolled: false)

      expect(run_job).to eq(1)
      expect(notified_at).to eq(Time.current)
    end

    it 'sends nothing with the flag off for the previous holder' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, holder_angler).and_return(false)

      expect { described_class.perform_now(trophy.id, a_catch.id) }.not_to have_enqueued_mail
      expect(notified_at).to be_nil
    end

    it 'job args and log line carry ids only' do
      holder_angler.update_columns(email: 'holder.private@example.com', display_name: 'Holder Hank')
      challenger.update_columns(email: 'challenger.private@example.com', display_name: 'Challenger Cal')
      secrets = [holder_angler.email, challenger.email, 'Holder Hank', 'Challenger Cal']
      io = StringIO.new
      logger = StructuredLog.logger(io)
      allow(Rails).to receive(:logger).and_return(logger)
      job_logger = ActiveJob::Base.logger
      ActiveJob::Base.logger = logger

      begin
        described_class.perform_later(trophy.id, a_catch.id)
        perform_enqueued_jobs(only: described_class)
      ensure
        ActiveJob::Base.logger = job_logger
      end

      notice = performed_jobs.sole
      mail_job = enqueued_jobs.sole
      expect(notice['arguments']).to eq([trophy.id, a_catch.id])
      expect(mail_job['job_class']).to eq('ActionMailer::MailDeliveryJob')
      expect(mail_job['arguments'].to_json).to include("User/#{holder_angler.id}")

      lines = io.string.lines.map { |line| JSON.parse(line) }
      event = lines.find { |line| line['event'] == 'trophy_beaten_notice' }
      expect(event).to include('trophy_id' => trophy.id, 'channel' => 'email', 'outcome' => 'queued')
      expect(event.keys - %w[time level env revision job job_id event trophy_id channel outcome]).to be_empty

      [notice.to_json, mail_job.to_json, io.string].each do |output|
        secrets.each { |secret| expect(output).not_to include(secret) }
      end
    end

    it 'logs a skipped email without the address' do
      holder_angler.update_columns(email_enrolled: false)
      io = StringIO.new
      allow(Rails).to receive(:logger).and_return(StructuredLog.logger(io))

      described_class.perform_now(trophy.id, a_catch.id)

      event = io.string.lines.map { |line| JSON.parse(line) }.find { |line| line['event'] == 'trophy_beaten_notice' }
      expect(event).to include('trophy_id' => trophy.id, 'channel' => 'email', 'outcome' => 'opted_out')
      expect(io.string).not_to include(holder_angler.email)
    end

    # S2F-046: the email is rendered by the queued mail job, after this job
    # checked Trophy.visible; the push and the cap are settled at job time.
    it 'delivers no email when the trophy is hidden before the mail job runs' do
      allow(PushNotifier).to receive(:notify)
      ActionMailer::Base.deliveries.clear

      described_class.perform_later(trophy.id, a_catch.id)
      perform_enqueued_jobs(only: described_class)
      expect(enqueued_jobs.pluck('job_class')).to eq(['ActionMailer::MailDeliveryJob'])
      expect(PushNotifier).to have_received(:notify).with(holder_angler, hash_including(url: '/trophies')).once
      expect(notified_at).to eq(Time.current)

      create(:report, reportable: trophy, user: create(:user))
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob)

      expect(ActionMailer::Base.deliveries).to be_empty
      expect(PushNotifier).to have_received(:notify).once
      expect(notified_at).to eq(Time.current)
      expect(Sentry).not_to have_received(:capture_exception)
    end

    # QA (S2F-046): the same path delivers when nothing changed, so the empty
    # deliveries above are the guard's doing, not the harness's.
    it 'delivers the email through the mail job when the trophy is still visible' do
      allow(PushNotifier).to receive(:notify)
      ActionMailer::Base.deliveries.clear

      described_class.perform_later(trophy.id, a_catch.id)
      perform_enqueued_jobs(only: described_class)
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob)

      expect(ActionMailer::Base.deliveries.map(&:to)).to eq([[holder_angler.email]])
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it "delivers no email when the trophy's catch turned private before the mail job runs" do
      allow(PushNotifier).to receive(:notify)
      ActionMailer::Base.deliveries.clear

      described_class.perform_later(trophy.id, a_catch.id)
      perform_enqueued_jobs(only: described_class)
      expect(enqueued_jobs.pluck('job_class')).to eq(['ActionMailer::MailDeliveryJob'])

      # update_column: the row stays parked on the now-private catch (an
      # update! would recompute and hand the record back to a_catch).
      b_catch.update_column(:public, false)
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob)

      expect(ActionMailer::Base.deliveries).to be_empty
      expect(PushNotifier).to have_received(:notify).once
      expect(notified_at).to eq(Time.current)
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it 'a Sentry event from a failed delivery carries no address' do
      allow(TrophyBeatenMailer).to receive(:record_beaten).and_raise(ArgumentError, 'boom')

      described_class.perform_now(trophy.id, a_catch.id)

      expect(Sentry).to have_received(:capture_exception).once do |error, **options|
        expect(error.message).to eq('boom')
        expect(options.to_json).not_to include(holder_angler.email, challenger.email)
        expect(options[:extra].keys).to contain_exactly(:dropped_job, :job_id, :executions)
      end
    end
  end

  describe 'the push (S2F-034)' do
    let(:fish) { create(:fish, name: 'Walleye') }
    let(:holder_spot) do
      create(:spot, name: 'Secret Cove Honey Hole', city: 'Brainerd', state: 'Minnesota', country: 'USA',
                    location: 'North Arm Narrows', address: '12 Bait Shop Road', lat: 46.358123, long: -94.200456,
                    users: [holder_angler])
    end
    let(:challenger_spot) do
      create(:spot, name: 'Hidden Walleye Reef', city: 'Walker', state: 'Wisconsin', country: 'USA',
                    location: 'South Point Bar', address: '99 Dockside Lane', lat: 47.101987, long: -94.587321,
                    users: [challenger])
    end
    let!(:a_catch) do
      create(:catch, :public, :with_photo, user: holder_angler, fish: fish, spot: holder_spot, length: 24, weight: nil)
    end
    let!(:b_catch) do
      create(:catch, :public, :with_photo, user: challenger, fish: fish, spot: challenger_spot, length: 26, weight: nil)
    end

    let(:push) do
      { title: 'Your record was beaten', body: 'A 26-inch walleye now holds your Longest Walleye trophy.',
        url: '/trophies' }
    end

    before do
      clear_enqueued_jobs # photo moderation and the notice itself, from the setup
      allow(PushNotifier).to receive(:notify)
    end

    it 'pushes the previous holder with the record and a Trophy Case link' do
      expect(trophy.catch).to eq(b_catch)

      expect { described_class.perform_now(trophy.id, a_catch.id) }
        .to have_enqueued_mail(TrophyBeatenMailer, :record_beaten).once

      expect(PushNotifier).to have_received(:notify).with(holder_angler, **push).once
      expect(PushNotifier).not_to have_received(:notify).with(challenger, any_args)
      expect(Sentry).not_to have_received(:capture_exception)
    end

    it 'uses pounds and the Heaviest title for a weight record' do
      a_catch.update!(weight: 5.2)
      b_catch.update!(weight: 6.8)
      weight_trophy = Trophy.find_by!(fish: fish, category: :weight)

      described_class.perform_now(weight_trophy.id, a_catch.id)

      expect(PushNotifier).to have_received(:notify)
        .with(holder_angler, **push, body: 'A 6.8-pound walleye now holds your Heaviest Walleye trophy.').once
    end

    it 'the trophy_beaten opt-out stops the push' do
      holder_angler.opt_out_of_email!(:trophy_beaten)

      expect { described_class.perform_now(trophy.id, a_catch.id) }.not_to have_enqueued_mail

      expect(PushNotifier).not_to have_received(:notify)
      expect(notified_at).to be_nil
    end

    it 'the global email opt-out does not stop the push' do
      holder_angler.update_columns(email_enrolled: false, email_opt_outs: %w[winback])

      expect { described_class.perform_now(trophy.id, a_catch.id) }.not_to have_enqueued_mail

      expect(PushNotifier).to have_received(:notify).with(holder_angler, **push).once
      expect(notified_at).to eq(Time.current)
    end

    it 'sends no push with the flag off for the previous holder' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, holder_angler).and_return(false)

      described_class.perform_now(trophy.id, a_catch.id)

      expect(PushNotifier).not_to have_received(:notify)
    end

    it 'one cap covers email and push' do
      expect { described_class.perform_now(trophy.id, a_catch.id) }
        .to have_enqueued_mail(TrophyBeatenMailer, :record_beaten).once
      expect(PushNotifier).to have_received(:notify).once

      # Another species, another record of the same member, within the day.
      pike = create(:fish, name: 'Northern Pike')
      other_previous = catch_for(holder_angler, length: 30, species: pike)
      catch_for(challenger, length: 34, species: pike)
      other_trophy = Trophy.find_by!(fish: pike, category: :length)
      clear_enqueued_jobs

      travel(24.hours - 1.second)
      expect { described_class.perform_now(other_trophy.id, other_previous.id) }.not_to have_enqueued_mail
      expect(PushNotifier).to have_received(:notify).once

      # A day on, the cap is free again and both channels go out.
      travel(1.second)
      expect { described_class.perform_now(other_trophy.id, other_previous.id) }
        .to have_enqueued_mail(TrophyBeatenMailer, :record_beaten).once
      expect(PushNotifier).to have_received(:notify).twice
      expect(PushNotifier).to have_received(:notify)
        .with(holder_angler, **push, body: 'A 34-inch northern pike now holds your Longest Northern Pike trophy.')
    end

    it 'push text carries no angler name and no location' do
      holder_angler.update_columns(email: 'holder.private@example.com', display_name: 'Holder Hank')
      challenger.update_columns(email: 'challenger.private@example.com', display_name: 'Challenger Cal')
      allow(PushNotifier).to receive(:notify).and_call_original
      create(:device_token, user: holder_angler)

      described_class.perform_now(trophy.id, a_catch.id)

      expect(PushNotifier).to have_received(:notify).once
      push_job = enqueued_jobs.find { |job| job['job_class'] == 'SendPushNotificationJob' }
      expect(push_job['arguments']).to eq([holder_angler.id, push[:title], push[:body], push[:url]])

      payload = push_job['arguments'].drop(1).join(' ')
      forbidden = [
        challenger.name, challenger.display_name, challenger.email,
        holder_angler.name, holder_angler.display_name, holder_angler.email,
        *[holder_spot, challenger_spot].flat_map do |spot|
          [spot.name, spot.city, spot.state, spot.location, spot.address, spot.location_label,
           spot.lat.to_s, spot.long.to_s, spot.lat.round(2).to_s, spot.long.round(2).to_s,
           spot.display_lat(nil).to_s, spot.display_long(nil).to_s]
        end
      ].compact_blank
      forbidden.each { |secret| expect(payload).not_to include(secret) }
      expect(payload).not_to match(/-?\d+\.\d{2,}/) # no coordinate-like number
    end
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
