# frozen_string_literal: true

# Mixed into content that users can flag (Post, Spot, Catch, Comment, Trophy,
# SpotReport). A record is "under review"
# the moment any user files a report on it, and stays hidden from public feeds
# until an admin resolves the report (Allow flips the report to dismissed; Delete
# destroys the record). Report.status is the single source of truth — there is no
# separate hidden flag to drift out of sync.
module Reportable
  extend ActiveSupport::Concern

  included do
    has_many :reports, as: :reportable, dependent: :destroy

    # Excludes any record that currently has a pending report.
    scope :not_under_review, lambda {
      where.not(id: Report.where(reportable_type: name, status: :pending).select(:reportable_id))
    }
  end

  def under_review?
    reports.pending.exists?
  end

  # Called by Report whenever this record's review state may have changed (a
  # report filed, resolved or withdrawn). Nothing to do by default; Catch
  # re-awards its species' trophies.
  def review_changed; end

  # The member who authored this content — the one notified when it's reported.
  # Most reportables belong to a single `user`; a Spot has many owners, so fall
  # back to its first owner.
  def content_author
    respond_to?(:user) ? user : users.first
  end
end
