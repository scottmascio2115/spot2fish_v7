# frozen_string_literal: true

class CatchShare
  # The rules one angler's catches have in common, and the same answers as
  # CatchShare#open_to? and #photo for a list of catches at once, in a fixed
  # number of queries (S2F-162: which cards get a Share button).
  module Rules
    # The ids among `catches` whose link would open for a signed-out visitor.
    # `user` is their angler; any other angler's catch is left out.
    def shareable_ids(user, catches)
      ids = catches.select { |record| record.public? && record.user_id == user.id }.map(&:id)
      return Set.new if ids.empty? || !may_share?(user)

      Catch.where(id: ids).not_under_review.ids.to_set
    end

    # The ids among `catches` whose current photo has no safe verdict, so that
    # #photo keeps it back. Load the photos first (with_attached_photo).
    def photo_pending_ids(catches)
      with_photo = catches.select { |record| record.photo.attached? }
      return Set.new if with_photo.empty?

      safe = screened_safe(with_photo.map { |record| record.photo.blob_id }).pluck(:blob_id)
      with_photo.reject { |record| safe.include?(record.photo.blob_id) }.to_set(&:id)
    end

    # The flag is asked about the angler, not the viewer: a signed-out visitor is
    # only "in" at `on`, so every link sent at an earlier stage would be a 404.
    # An angler with no birthdate may share (Scott, 2026-12-21).
    def may_share?(angler)
      FeatureFlag.enabled?(:catch_share_link, angler) && !angler.smoke_test? && !minor?(angler) &&
        !angler.posting_suspended?
    end

    # The screening rows that clear a file for the link.
    def screened_safe(blob_ids)
      PhotoScreening.where(blob_id: blob_ids, status: 'safe')
    end

    private

    def minor?(angler)
      age = angler.age
      age.present? && age < ADULT_AGE
    end
  end
end
