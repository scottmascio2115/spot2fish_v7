# frozen_string_literal: true

# Safety net for photo moderation. Every uploaded post photo, catch photo and
# avatar is meant to go through ModeratePhotoJob, but a job can be lost, can
# give up after an Azure outage, or may never have been enqueued at all
# (photos uploaded before the upload-ordering fix were never screened). This
# finds photos with no verdict (see PhotoScreening) and puts them through the
# job again, newest first, a few at a time.
#
# Run hourly by Solid Queue's scheduler (config/recurring.yml).
#
# Cost: every photo it re-queues is one Azure AI Content Safety image analysis
# (a job that has to retry may make up to ModeratePhotoJob::ATTEMPTS calls, but
# those are failed calls). The number re-queued is capped per day by
# PHOTO_MODERATION_SWEEP_DAILY_LIMIT (default 48, so 2 per hourly run; 0
# switches the sweep off). See docs/azure_cost_controls.md.
#
# Left alone:
#   * files younger than SETTLE_TIME: the upload's own job, with its retries,
#     may still be working on them;
#   * files that MAX_ATTEMPTS jobs have already given up on. Those need a
#     person or an agent (OperationsCheck reports them), not another call;
#   * house assets nobody uploaded: the preset avatars and the official
#     personas' avatars, which skip moderation when they are attached.
class PhotoModerationSweep
  DAILY_LIMIT_ENV = 'PHOTO_MODERATION_SWEEP_DAILY_LIMIT'
  DEFAULT_DAILY_LIMIT = 48
  RUNS_PER_DAY = 24
  SETTLE_TIME = 30.minutes
  MAX_ATTEMPTS = 3
  MODERATED = %w[Post Catch User].freeze

  class << self
    # Re-queues up to one run's share of unscreened photos. Returns how many.
    def call(now: Time.current)
      return 0 unless ContentModerationService.enabled?

      attachments = pending(now: now).limit(per_run_limit).to_a
      attachments.each do |attachment|
        ModeratePhotoJob.perform_later(attachment.record_type, attachment.record_id, attachment.name)
      end
      Rails.logger.info("[photo-sweep] re-queued #{attachments.size} unscreened photo(s)") if attachments.any?
      attachments.size
    end

    def daily_limit
      Integer(ENV.fetch(DAILY_LIMIT_ENV, DEFAULT_DAILY_LIMIT), 10).clamp(0, 10_000)
    rescue ArgumentError, TypeError
      DEFAULT_DAILY_LIMIT
    end

    def per_run_limit
      (daily_limit / RUNS_PER_DAY.to_f).ceil
    end

    # Photos the sweep would still re-queue, newest first.
    def pending(now: Time.current)
      unscreened(now: now)
        .where('photo_screenings.id IS NULL OR photo_screenings.attempts < ?', MAX_ATTEMPTS)
        .order('active_storage_attachments.blob_id DESC')
    end

    # Photos that jobs keep giving up on: these are not retried any more.
    def abandoned
      moderated_attachments.joins('INNER JOIN photo_screenings ON photo_screenings.blob_id = ' \
                                  'active_storage_attachments.blob_id')
                           .where(photo_screenings: { status: 'failed', attempts: MAX_ATTEMPTS.. })
    end

    # Every settled, moderated photo that has no verdict.
    def unscreened(now: Time.current)
      moderated_attachments
        .joins(:blob)
        .joins('LEFT JOIN photo_screenings ON photo_screenings.blob_id = active_storage_attachments.blob_id')
        .where(active_storage_blobs: { created_at: ..(now - SETTLE_TIME) })
        .where("photo_screenings.id IS NULL OR photo_screenings.status = 'failed'")
    end

    private

    def moderated_attachments
      pairs = MODERATED.map { |name| [name, name.constantize.moderated_attachment] }
      scope = ActiveStorage::Attachment.where(pairs.map { '(record_type = ? AND name = ?)' }.join(' OR '),
                                              *pairs.flatten)
      scope = scope.where.not(blob_id: ActiveStorage::Blob.where(checksum: preset_checksums))
      scope.where("NOT (record_type = 'User' AND record_id IN (?))", User.official.select(:id))
    end

    # The committed preset avatars, as Active Storage records their checksum.
    def preset_checksums
      @preset_checksums ||= DefaultAvatars::DIR.glob('*.png').map { |path| Digest::MD5.file(path).base64digest }
    end
  end
end
