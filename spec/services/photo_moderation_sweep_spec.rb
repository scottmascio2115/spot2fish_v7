# frozen_string_literal: true

require 'rails_helper'

# The safety net behind photo moderation: a photo whose job failed or never ran
# has no verdict (PhotoScreening), and the sweep puts it through the job again,
# a bounded number at a time.
RSpec.describe PhotoModerationSweep, :photo_moderation, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  # Photos that failed before this date were abandoned by the code before the
  # Azure 400 fix (S2F-030) and are screened once more (S2F-038).
  let(:cutoff) { Time.utc(2027, 1, 1) }
  let(:safe) { ContentModerationService::Result.new(flagged: []) }
  let(:unsafe) { ContentModerationService::Result.new(flagged: [{ category: 'Sexual', severity: 6 }]) }

  before do
    allow(ContentModerationService).to receive(:configured?).and_return(true)
    allow(Sentry).to receive(:capture_exception)
    allow(Sentry).to receive(:capture_message)
  end

  def stub_service(result)
    service = instance_double(ContentModerationService, analyze_image: result)
    allow(ContentModerationService).to receive(:new).and_return(service)
    service
  end

  def failing_service(error = ContentModerationService::Error)
    service = instance_double(ContentModerationService)
    allow(service).to receive(:analyze_image).and_raise(error, 'boom')
    allow(ContentModerationService).to receive(:new).and_return(service)
    service
  end

  # A record with a photo that was uploaded `age` ago and that no job has
  # screened: the upload's own job is discarded, as if it never ran.
  def with_photo(record, name = :photo, age: 2.hours, bytes: nil)
    record.public_send(name).attach(io: StringIO.new(bytes || "img-#{SecureRandom.hex(4)}"), filename: 'x.png',
                                    content_type: 'image/png')
    record.public_send(name).blob.update_columns(created_at: age.ago)
    clear_enqueued_jobs
    record
  end

  def with_env(value)
    original = ENV.fetch(described_class::DAILY_LIMIT_ENV, nil)
    ENV[described_class::DAILY_LIMIT_ENV] = value
    yield
  ensure
    ENV[described_class::DAILY_LIMIT_ENV] = original
  end

  describe 'what it picks up' do
    it 're-queues a post photo, a catch photo and an avatar that were never screened' do
      post = with_photo(create(:post))
      catch_record = with_photo(create(:catch))
      user = with_photo(create(:user), :avatar)
      clear_enqueued_jobs

      with_env('240') { expect(described_class.call).to eq(3) }

      expect(ModeratePhotoJob).to have_been_enqueued.with('Post', post.id, 'photo')
      expect(ModeratePhotoJob).to have_been_enqueued.with('Catch', catch_record.id, 'photo')
      expect(ModeratePhotoJob).to have_been_enqueued.with('User', user.id, 'avatar')
    end

    it 'screens the photo for real when the re-queued job runs, and then leaves it alone' do
      create(:user, :admin)
      post = with_photo(create(:post))
      service = stub_service(unsafe)

      perform_enqueued_jobs(only: ModeratePhotoJob) { described_class.call }

      expect(service).to have_received(:analyze_image).once
      expect(post.reload).to be_under_review
      expect(PhotoScreening.find_by(blob_id: post.photo.blob.id)).to have_attributes(status: 'flagged')
      expect { described_class.call }.not_to have_enqueued_job(ModeratePhotoJob)
    end

    it 'leaves a photo that already has a verdict alone' do
      post = with_photo(create(:post))
      PhotoScreening.record_verdict(post.photo.blob.id, safe: true)

      expect { described_class.call }.not_to have_enqueued_job(ModeratePhotoJob)
      expect(described_class.pending.count).to eq(0)
    end

    it 'leaves a fresh upload to its own job' do
      with_photo(create(:post), age: 5.minutes)

      expect { described_class.call }.not_to have_enqueued_job(ModeratePhotoJob)
    end

    it 'takes the newest photos first' do
      older = with_photo(create(:post), age: 3.days)
      newer = with_photo(create(:post), age: 2.hours)

      with_env('24') { described_class.call }

      expect(ModeratePhotoJob).to have_been_enqueued.with('Post', newer.id, 'photo')
      expect(ModeratePhotoJob).not_to have_been_enqueued.with('Post', older.id, 'photo')
    end

    it 'ignores attachments that are not moderated photos' do
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('doc'), filename: 'doc.txt')
      blob.update_columns(created_at: 2.hours.ago)
      ActiveStorage::Attachment.create!(name: 'cover', record: create(:post), blob: blob)

      expect(described_class.pending.count).to eq(0)
    end

    it 'skips the house assets nobody uploaded: preset avatars and official personas' do
      preset = create(:user)
      DefaultAvatars.attach(preset, DefaultAvatars.keys.first)
      preset.save!
      preset.avatar.blob.update_columns(created_at: 2.hours.ago)
      with_photo(create(:user, :official), :avatar)
      clear_enqueued_jobs

      expect { described_class.call }.not_to have_enqueued_job(ModeratePhotoJob)
      expect(described_class.unscreened.count).to eq(0)
    end

    it 'does nothing when moderation is not configured' do
      with_photo(create(:post))
      allow(ContentModerationService).to receive(:configured?).and_return(false)

      expect(described_class.call).to eq(0)
      expect(ModeratePhotoJob).not_to have_been_enqueued
    end
  end

  describe 'the cost bound' do
    before { 5.times { with_photo(create(:post)) } }

    it 're-queues 2 photos per hourly run by default: 48 a day' do
      expect(described_class.daily_limit).to eq(48)
      expect(described_class.call).to eq(2)
      expect(enqueued_jobs.count { |job| job['job_class'] == 'ModeratePhotoJob' }).to eq(2)
    end

    it 'never exceeds the daily limit over a day of runs, whatever the backlog' do
      40.times { with_photo(create(:post)) }
      service = stub_service(safe)

      with_env('30') do
        perform_enqueued_jobs(only: ModeratePhotoJob) { described_class::RUNS_PER_DAY.times { described_class.call } }
      end

      # 30 a day is rounded up to 2 a run: 48 at the very most.
      expect(service).to have_received(:analyze_image).at_most(48).times
      expect(service).to have_received(:analyze_image).exactly(45).times
    end

    it 'follows PHOTO_MODERATION_SWEEP_DAILY_LIMIT' do
      with_env('96') { expect(described_class.call).to eq(4) }
    end

    it 'is switched off by a limit of 0' do
      with_env('0') { expect(described_class.call).to eq(0) }
      expect(ModeratePhotoJob).not_to have_been_enqueued
    end

    it 'falls back to the default for a value that is not a number' do
      with_env('lots') { expect(described_class.daily_limit).to eq(48) }
    end

    it 'caps an absurd value' do
      with_env('99999999') { expect(described_class.daily_limit).to eq(10_000) }
    end
  end

  describe 'a photo the job keeps failing on' do
    let!(:post) { with_photo(create(:post)) }
    let(:blob_id) { post.photo.blob.id }

    def sweep_and_run
      perform_enqueued_jobs(only: ModeratePhotoJob) { described_class.call }
    end

    it 'is marked failed when the job gives up, and tried again by the next sweep' do
      service = failing_service

      sweep_and_run

      expect(service).to have_received(:analyze_image).exactly(ModeratePhotoJob::ATTEMPTS).times
      expect(PhotoScreening.find_by(blob_id: blob_id)).to have_attributes(status: 'failed', attempts: 1)
      expect { described_class.call }.to have_enqueued_job(ModeratePhotoJob).with('Post', post.id, 'photo')
    end

    it 'is given up on after MAX_ATTEMPTS sweeps, so it cannot be retried for ever' do
      service = failing_service
      # Failing after the cutoff: no one-time re-screen (see below).
      travel_to([Time.current, cutoff].max + 1.day)

      (described_class::MAX_ATTEMPTS + 2).times { sweep_and_run }

      expect(service).to have_received(:analyze_image)
        .exactly(described_class::MAX_ATTEMPTS * ModeratePhotoJob::ATTEMPTS).times
      expect(described_class.pending.count).to eq(0)
      expect(described_class.abandoned.count).to eq(1)
      expect(described_class.unscreened.count).to eq(1)
    end

    it 'counts an unexpected error as an attempt too' do
      failing_service(NoMethodError)

      sweep_and_run

      expect(PhotoScreening.find_by(blob_id: blob_id)).to have_attributes(status: 'failed', attempts: 1)
    end

    it 'gets its verdict when a later sweep succeeds' do
      failing_service
      sweep_and_run
      stub_service(safe)

      sweep_and_run

      expect(PhotoScreening.find_by(blob_id: blob_id)).to have_attributes(status: 'safe')
      expect(described_class.unscreened.count).to eq(0)
    end
  end

  # Photos the code before S2F-030 gave up on (every job failed with an Azure
  # 400): failed, MAX_ATTEMPTS attempts, last failure before the cutoff. They
  # get exactly one more job.
  describe 'a photo abandoned before the fix' do
    let(:now) { cutoff - 1.week }

    before { travel_to(now) }

    # A post photo uploaded three weeks ago that MAX_ATTEMPTS jobs gave up on,
    # the last of them `failed_at`.
    def abandoned_photo(failed_at: cutoff - 2.weeks, attempts: described_class::MAX_ATTEMPTS, age: 3.weeks)
      post = with_photo(create(:post), age: age)
      PhotoScreening.create!(blob_id: post.photo.blob.id, status: 'failed', attempts: attempts,
                             created_at: failed_at, updated_at: failed_at)
      post
    end

    def screening(post)
      PhotoScreening.find_by(blob_id: post.photo.blob.id)
    end

    def sweep_and_run
      perform_enqueued_jobs(only: ModeratePhotoJob) { described_class.call }
    end

    it 'has the cutoff the card set: a couple of weeks after the fix' do
      expect(described_class::RESCREEN_ABANDONED_BEFORE).to eq(cutoff)
    end

    it 're-queues a photo abandoned before the fix once' do
      post = abandoned_photo

      expect(described_class.call).to eq(1)

      expect(ModeratePhotoJob).to have_been_enqueued.with('Post', post.id, 'photo').once
      # Nothing reset: the row is as it was until the job itself reports back.
      expect(screening(post)).to have_attributes(status: 'failed', attempts: described_class::MAX_ATTEMPTS)
      expect(described_class.pending.count).to eq(0)
      expect(described_class.abandoned.count).to eq(1)
    end

    it 'does not re-queue it a second time after it fails again' do
      post = abandoned_photo
      service = failing_service

      sweep_and_run

      expect(service).to have_received(:analyze_image).exactly(ModeratePhotoJob::ATTEMPTS).times
      expect(screening(post)).to have_attributes(status: 'failed', attempts: described_class::MAX_ATTEMPTS + 1)
      travel_to(now + 1.day)
      expect { 3.times { described_class.call } }.not_to have_enqueued_job(ModeratePhotoJob)
      expect(described_class.rescreenable.count).to eq(0)
      expect(described_class.abandoned.count).to eq(1)
    end

    it 'records a failure, never a verdict, when the re-screen fails' do
      post = abandoned_photo
      failing_service(ContentModerationService::PermanentError)

      sweep_and_run

      expect(screening(post).status).to eq('failed')
      expect(post.reload).not_to be_under_review
    end

    it 'leaves photos abandoned after the cutoff alone' do
      travel_to(cutoff + 1.week)
      on_cutoff = abandoned_photo(failed_at: cutoff)
      after_cutoff = abandoned_photo(failed_at: cutoff + 1.day)

      expect { described_class.call }.not_to have_enqueued_job(ModeratePhotoJob)
      expect(described_class.rescreenable.count).to eq(0)
      expect(screening(on_cutoff)).to have_attributes(status: 'failed', attempts: described_class::MAX_ATTEMPTS)
      expect(screening(after_cutoff)).to have_attributes(status: 'failed', attempts: described_class::MAX_ATTEMPTS)
    end

    it 'leaves a photo with more than MAX_ATTEMPTS attempts alone' do
      abandoned_photo(attempts: described_class::MAX_ATTEMPTS + 1)

      expect { described_class.call }.not_to have_enqueued_job(ModeratePhotoJob)
      expect(PhotoScreening.count).to eq(1)
    end

    it 'leaves a photo whose file is not settled yet alone' do
      abandoned_photo(age: 5.minutes)

      expect(described_class.rescreenable.count).to eq(0)
    end

    it 'takes the newest abandoned photos first' do
      older = abandoned_photo
      newer = abandoned_photo

      with_env('24') { described_class.call }

      expect(ModeratePhotoJob).to have_been_enqueued.with('Post', newer.id, 'photo')
      expect(ModeratePhotoJob).not_to have_been_enqueued.with('Post', older.id, 'photo')
    end

    it 'fills the per-run limit with pending photos first' do
      older = abandoned_photo
      newer = abandoned_photo
      never_screened = with_photo(create(:post))
      allow(Rails.logger).to receive(:info).and_call_original

      expect(described_class.call).to eq(2)

      expect(ModeratePhotoJob).to have_been_enqueued.with('Post', never_screened.id, 'photo')
      expect(ModeratePhotoJob).to have_been_enqueued.with('Post', newer.id, 'photo')
      expect(ModeratePhotoJob).not_to have_been_enqueued.with('Post', older.id, 'photo')
      expect(Rails.logger).to have_received(:info)
        .with('[photo-sweep] re-queued 2 unscreened photo(s), 1 of them abandoned before the fix')
    end

    it 'gives every slot to pending photos when there are enough of them' do
      abandoned_photo
      pending_posts = Array.new(2) { with_photo(create(:post)) }

      expect(described_class.call).to eq(2)

      pending_posts.each { |post| expect(ModeratePhotoJob).to have_been_enqueued.with('Post', post.id, 'photo') }
      expect(enqueued_jobs.count { |job| job['job_class'] == 'ModeratePhotoJob' }).to eq(2)
    end

    it 'never re-screens when the sweep is switched off' do
      abandoned_photo

      with_env('0') { expect(described_class.call).to eq(0) }
      expect(ModeratePhotoJob).not_to have_been_enqueued
    end

    describe 'what it costs in Azure calls' do
      it 'a pre-cutoff abandoned photo gets exactly one extra job' do
        post = with_photo(create(:post))
        service = failing_service

        (described_class::MAX_ATTEMPTS + 3).times { sweep_and_run }

        # MAX_ATTEMPTS sweeps, then one re-screen: 20 calls in its lifetime.
        expect(service).to have_received(:analyze_image)
          .exactly((described_class::MAX_ATTEMPTS + 1) * ModeratePhotoJob::ATTEMPTS).times
        expect(service).to have_received(:analyze_image).at_most(20).times
        expect(screening(post).attempts).to eq(described_class::MAX_ATTEMPTS + 1)
      end

      it 'a photo Azure always refuses costs one call per sweep and exactly one more after MAX_ATTEMPTS' do
        post = with_photo(create(:post))
        service = failing_service(ContentModerationService::PermanentError)

        (described_class::MAX_ATTEMPTS + 3).times { sweep_and_run }

        expect(service).to have_received(:analyze_image).exactly(described_class::MAX_ATTEMPTS + 1).times
        expect(screening(post)).to have_attributes(status: 'failed', attempts: described_class::MAX_ATTEMPTS + 1)
      end

      it 're-screens stay inside the daily limit' do
        abandoned = Array.new(30) { abandoned_photo }
        30.times { with_photo(create(:post)) }
        service = stub_service(safe)

        perform_enqueued_jobs(only: ModeratePhotoJob) { described_class::RUNS_PER_DAY.times { described_class.call } }

        # 60 photos waiting, 48 jobs a day: the 30 pending ones first, then 18
        # re-screens, and not one job more.
        expect(service).to have_received(:analyze_image).exactly(described_class.daily_limit).times
        rescreened = PhotoScreening.where(blob_id: abandoned.map { |post| post.photo.blob.id }, status: 'safe')
        expect(rescreened.count).to eq(18)
      end
    end
  end

  # End to end: the real job and service, Azure faked at the HTTP level, then
  # the ten-minute operations check through the real Sentry SDK.
  describe 'the abandoned-photo alarm', :content_safety_stub, :sentry_capture do
    let(:requests) { [] }

    before do
      travel_to(cutoff - 1.week)
      allow(Sentry).to receive(:capture_message).and_call_original
      allow(Sentry).to receive(:capture_exception).and_call_original
      use_content_safety_stub
      stub_content_safety_limits(requests)
    end

    def alarms
      sentry_error_events.grep_v(Sentry::CheckInEvent).map { |event| sent(event)['message'] }
    end

    def check_in_statuses
      sentry_events.grep(Sentry::CheckInEvent).map { |event| sent(event)['status'] }
    end

    it 'clears the abandoned-photo alarm once a pre-fix photo is screened' do
      large = TestImages.png(width: 6000, height: 4000, noise: true)
      post = with_photo(create(:post), age: 3.weeks, bytes: large)
      failed_at = cutoff - 2.weeks
      PhotoScreening.create!(blob_id: post.photo.blob.id, status: 'failed', attempts: described_class::MAX_ATTEMPTS,
                             created_at: failed_at, updated_at: failed_at)

      expect(OperationsCheck.call).to be(false)
      expect(alarms).to eq(['Photos could not be screened by moderation'])
      expect(check_in_statuses).to eq(['error'])
      clear_sentry_events

      perform_enqueued_jobs(only: ModeratePhotoJob) { described_class.call }

      expect(requests.size).to eq(1)
      expect(PhotoScreening.find_by(blob_id: post.photo.blob.id).status).to eq('safe')
      expect(OperationsCheck.call).to be(true)
      expect(alarms).to be_empty
      expect(check_in_statuses).to eq(['ok'])
    end
  end

  # Independent QA checks (S2F-038): edges the examples above do not pin.
  describe 'the one-time re-screen, at its edges' do
    let(:now) { cutoff - 1.week }

    before { travel_to(now) }

    def abandon(record, failed_at: cutoff - 2.weeks)
      blob_id = record.public_send(record.is_a?(User) ? :avatar : :photo).blob.id
      PhotoScreening.create!(blob_id: blob_id, status: 'failed', attempts: described_class::MAX_ATTEMPTS,
                             created_at: failed_at, updated_at: failed_at)
      record
    end

    def sweep_and_run
      perform_enqueued_jobs(only: ModeratePhotoJob) { described_class.call }
    end

    it 're-queues a photo whose last failure was one second before the cutoff' do
      post = abandon(with_photo(create(:post), age: 3.weeks), failed_at: cutoff - 1.second)

      expect { described_class.call }.to have_enqueued_job(ModeratePhotoJob).with('Post', post.id, 'photo')
    end

    it 're-queues abandoned catch photos and avatars too, not only post photos' do
      catch_record = abandon(with_photo(create(:catch), age: 3.weeks))
      user = abandon(with_photo(create(:user), :avatar, age: 3.weeks))

      expect(described_class.call).to eq(2)

      expect(ModeratePhotoJob).to have_been_enqueued.with('Catch', catch_record.id, 'photo')
      expect(ModeratePhotoJob).to have_been_enqueued.with('User', user.id, 'avatar')
    end

    it 'never re-screens the house assets: preset avatars and official personas' do
      preset = create(:user)
      DefaultAvatars.attach(preset, DefaultAvatars.keys.first)
      preset.save!
      preset.avatar.blob.update_columns(created_at: 3.weeks.ago)
      abandon(preset)
      abandon(with_photo(create(:user, :official), :avatar, age: 3.weeks))
      clear_enqueued_jobs

      expect { described_class.call }.not_to have_enqueued_job(ModeratePhotoJob)
      expect(described_class.rescreenable.count).to eq(0)
    end

    it 'still re-screens a pre-cutoff photo when the sweep first runs after the cutoff' do
      post = abandon(with_photo(create(:post), age: 3.weeks), failed_at: cutoff - 1.day)
      travel_to(cutoff + 3.days)

      expect { described_class.call }.to have_enqueued_job(ModeratePhotoJob).with('Post', post.id, 'photo')
    end

    it 'leaves the photo alone for good once the re-screen gives it a verdict' do
      create(:user, :admin)
      safe_post = abandon(with_photo(create(:post), age: 3.weeks))
      flagged_post = abandon(with_photo(create(:post), age: 3.weeks))
      service = instance_double(ContentModerationService)
      allow(service).to receive(:analyze_image).and_return(safe, unsafe)
      allow(ContentModerationService).to receive(:new).and_return(service)

      sweep_and_run
      travel_to(now + 2.days)

      expect { 5.times { described_class.call } }.not_to have_enqueued_job(ModeratePhotoJob)
      expect(service).to have_received(:analyze_image).twice
      statuses = PhotoScreening.where(blob_id: [safe_post, flagged_post].map { |post| post.photo.blob.id })
                               .pluck(:status)
      expect(statuses).to contain_exactly('safe', 'flagged')
      expect(described_class.abandoned.count).to eq(0)
    end

    it 'deletes nothing and resets no counter when it re-queues' do
      posts = Array.new(2) { abandon(with_photo(create(:post), age: 3.weeks)) }
      before_rows = PhotoScreening.order(:id).pluck(:id, :status, :attempts, :updated_at)

      expect do
        with_env('240') { described_class.call }
      end.not_to(change { [ActiveStorage::Attachment.count, ActiveStorage::Blob.count, Report.count] })

      expect(enqueued_jobs.count { |job| job['job_class'] == 'ModeratePhotoJob' }).to eq(posts.size)
      expect(PhotoScreening.order(:id).pluck(:id, :status, :attempts, :updated_at)).to eq(before_rows)
    end

    it 'gives no re-screen slot when a one-a-run limit is taken by a pending photo' do
      abandon(with_photo(create(:post), age: 3.weeks))
      pending_post = with_photo(create(:post))

      with_env('24') { expect(described_class.call).to eq(1) }

      expect(ModeratePhotoJob).to have_been_enqueued.with('Post', pending_post.id, 'photo').once
      expect(enqueued_jobs.count { |job| job['job_class'] == 'ModeratePhotoJob' }).to eq(1)
    end
  end

  describe 'a job that was lost' do
    it 'is found again: the upload enqueued nothing, the sweep does' do
      # As for a photo uploaded before the upload-ordering fix, or a job that
      # disappeared with its queue row.
      post = with_photo(create(:post), age: 40.minutes)

      expect(described_class.unscreened.count).to eq(1)
      expect { described_class.call }.to have_enqueued_job(ModeratePhotoJob).with('Post', post.id, 'photo')
    end
  end
end
