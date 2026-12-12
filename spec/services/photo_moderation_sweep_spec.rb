# frozen_string_literal: true

require 'rails_helper'

# The safety net behind photo moderation: a photo whose job failed or never ran
# has no verdict (PhotoScreening), and the sweep puts it through the job again,
# a bounded number at a time.
RSpec.describe PhotoModerationSweep, :photo_moderation, type: :job do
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
    record.public_send(name).blob.update_columns(created_at: age.ago) # rubocop:disable Rails/SkipsModelValidations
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
      blob.update_columns(created_at: 2.hours.ago) # rubocop:disable Rails/SkipsModelValidations
      ActiveStorage::Attachment.create!(name: 'cover', record: create(:post), blob: blob)

      expect(described_class.pending.count).to eq(0)
    end

    it 'skips the house assets nobody uploaded: preset avatars and official personas' do
      preset = create(:user)
      DefaultAvatars.attach(preset, DefaultAvatars.keys.first)
      preset.save!
      preset.avatar.blob.update_columns(created_at: 2.hours.ago) # rubocop:disable Rails/SkipsModelValidations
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
