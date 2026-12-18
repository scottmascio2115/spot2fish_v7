# frozen_string_literal: true

# A user's report of offensive/inappropriate content (Post, Spot, Catch, Comment,
# Trophy or SpotReport).
class Report < ApplicationRecord
  belongs_to :user
  belongs_to :reportable, polymorphic: true

  enum :status, { pending: 0, reviewed: 1, dismissed: 2 }

  validates :user_id, uniqueness: { scope: %i[reportable_type reportable_id] }

  after_destroy :notify_reportable, unless: :reportable_being_destroyed?
  # Whether the reported record is under review is derived from its reports,
  # so anything that follows from that (a catch under review cannot hold a
  # trophy) is brought up to date here, in the same transaction.
  after_save :notify_reportable

  # For writes that skip callbacks (Admin::ReportsController#allow dismisses
  # with update_all).
  def self.review_changed(reportable)
    reportable&.review_changed
  end

  private

  def notify_reportable
    self.class.review_changed(reportable)
  end

  # The reported record is on its way out and is taking its reports with it
  # (`has_many :reports, dependent: :destroy`); it settles its own trophies
  # once it is gone. Re-awarding now would count it as cleared of review.
  def reportable_being_destroyed?
    destroyed_by_association&.options&.dig(:as) == :reportable
  end
end
