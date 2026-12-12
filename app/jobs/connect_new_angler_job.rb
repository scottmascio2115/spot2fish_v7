# frozen_string_literal: true

# Seeds a brand-new angler's social graph after sign-up: they follow the
# official accounts (founder + guides), then the founder follows them back as
# their first follower. Enqueued by Users::RegistrationsController#create so
# the sign-up request does not pay for ~10 follows inline.
#
# Idempotent: FollowGraph#follow is a find_or_create_by over a unique index,
# so a re-run only creates the follows still missing and the Follow callbacks
# (first-follower mail, "New follower" push) fire at most once per edge. The
# job only enqueues mail and push, never sends, so it is safe to re-run after a
# killed worker. A follow that fails validation (a block in either direction)
# is skipped, as before.
class ConnectNewAnglerJob < ApplicationJob
  queue_as :default
  self.recover_after_process_death = true

  # A concurrent run inserted the same follow first: the retry finds the edge
  # and completes the remaining accounts.
  retry_transient ActiveRecord::RecordNotUnique, attempts: 3

  def perform(user_id)
    user = User.find_by(id: user_id)
    # Gone before the job ran, or a smoke account (kept out of the graph).
    return if user.nil? || user.smoke_test?

    user.follow_official_accounts
    User.founder_account&.follow(user)
  end
end
