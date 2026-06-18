# frozen_string_literal: true

# Mixed into content that users can flag (Post, Spot, Catch, Comment). A record is "under review"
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
end
