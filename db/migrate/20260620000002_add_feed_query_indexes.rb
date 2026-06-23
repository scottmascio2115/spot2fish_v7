# frozen_string_literal: true

# Indexes targeting the hottest read paths: the moderation gate that runs on
# every feed/discover/profile load, and the public-catch lookups behind the
# feed and profile stats. See the per-index comments for the driving query.
class AddFeedQueryIndexes < ActiveRecord::Migration[8.0]
  def change
    # Reportable.not_under_review runs on every feed/discover/profile render:
    #   reports WHERE reportable_type = ? AND status = pending → reportable_id
    # Partial (status = 0) keeps it tiny — pending reports are rare — and lets
    # the same index serve Report.pending (admin queue) and reports.pending?.
    add_index :reports, %i[reportable_type reportable_id],
              where: 'status = 0',
              name: 'index_reports_pending_on_reportable'

    # Feed: Catch.where(user_id: ...).shared_publicly
    # Profile stats: Catch.shared_publicly.where(user_id: ids).group(:user_id)
    # Public catches are the minority, so a partial index stays small.
    add_index :catches, :user_id,
              where: 'public = true',
              name: 'index_catches_on_user_id_public'

    # Logbook: current_user.catches.ordered (ORDER BY caught_at DESC per user).
    add_index :catches, %i[user_id caught_at],
              name: 'index_catches_on_user_id_and_caught_at'
  end
end
