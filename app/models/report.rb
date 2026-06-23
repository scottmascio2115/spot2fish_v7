# frozen_string_literal: true

# A user's report of offensive/inappropriate content (Post, Spot, Catch or Comment).
class Report < ApplicationRecord
  belongs_to :user
  belongs_to :reportable, polymorphic: true

  enum :status, { pending: 0, reviewed: 1, dismissed: 2 }

  validates :user_id, uniqueness: { scope: %i[reportable_type reportable_id] }
end
