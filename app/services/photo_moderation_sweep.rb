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
# those are failed calls; an Azure 4xx is one call). The number re-queued is
# capped per day by PHOTO_MODERATION_SWEEP_DAILY_LIMIT (default 48, so 2 per
# hourly run; 0 switches the sweep off), one-time re-screens included. A photo
# costs at most MAX_ATTEMPTS jobs, plus one for a photo abandoned before
# RESCREEN_ABANDONED_BEFORE: 20 calls at the very most. See
# docs/azure_cost_controls.md.
#
# Left alone:
#   * files younger than SETTLE_TIME: the upload's own job, with its retries,
#     may still be working on them;
#   * files that MAX_ATTEMPTS jobs have already given up on. Those need a
#     person or an agent (OperationsCheck reports them), not another call.
#     One exception, once: photos given up on before RESCREEN_ABANDONED_BEFORE
#     (most failed with an Azure 400 before photos were downscaled) get one
#     more job when a run has slots left over. If that fails too their
#     attempts go past MAX_ATTEMPTS and nothing re-queues them again;
#   * house assets nobody uploaded: the preset avatars and the official
#     personas' avatars, which skip moderation when they are attached.
class PhotoModerationSweep
  DAILY_LIMIT_ENV = 'PHOTO_MODERATION_SWEEP_DAILY_LIMIT'
  DEFAULT_DAILY_LIMIT = 48
  RUNS_PER_DAY = 24
  SETTLE_TIME = 30.minutes
  MAX_ATTEMPTS = 3
  # Photos abandoned before this were given up on by the code before the
  # Azure 400 fix (S2F-030, merged 2026-12-13: photos now go as a 2048 px
  # JPEG and a 4xx is not retried), or in the days right after it. Each gets
  # exactly one more job. Remove with `rescreenable` once it has passed.
  RESCREEN_ABANDONED_BEFORE = Time.utc(2027, 1, 1)
  MODERATED = %w[Post Catch User].freeze

  class << self
    # Re-queues up to one run's share of unscreened photos: pending ones first,
    # then the one-time re-screens. Returns how many.
    def call(now: Time.current)
      return 0 unless ContentModerationService.enabled?

      attachments, rescreens = run_batch(now)
      (attachments + rescreens).each do |attachment|
        ModeratePhotoJob.perform_later(attachment.record_type, attachment.record_id, attachment.name)
      end
      log_run(attachments.size + rescreens.size, rescreens.size)
      attachments.size + rescreens.size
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

    # Photos abandoned before RESCREEN_ABANDONED_BEFORE with exactly
    # MAX_ATTEMPTS attempts, settled, newest first: each is due one more job.
    def rescreenable(now: Time.current)
      abandoned
        .joins(:blob)
        .where(active_storage_blobs: { created_at: ..(now - SETTLE_TIME) })
        .where(photo_screenings: { attempts: MAX_ATTEMPTS })
        .where(photo_screenings: { updated_at: ...RESCREEN_ABANDONED_BEFORE })
        .order('active_storage_attachments.blob_id DESC')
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

    # One run's share: pending photos first (at most two queries, each limited).
    def run_batch(now)
      limit = per_run_limit
      attachments = pending(now: now).limit(limit).to_a
      slots = limit - attachments.size
      [attachments, slots.positive? ? rescreenable(now: now).limit(slots).to_a : []]
    end

    def log_run(total, rescreens)
      return if total.zero?

      Rails.logger.info("[photo-sweep] re-queued #{total} unscreened photo(s)" \
                        "#{", #{rescreens} of them abandoned before the fix" if rescreens.positive?}")
    end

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
