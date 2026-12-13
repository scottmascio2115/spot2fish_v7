# frozen_string_literal: true

# Decides whether a change of Trophy Case holder is a real new record, one
# that should tell the previous holder "your record was beaten", and if so
# queues TrophyBeatenNoticeJob once the save commits.
#
# TrophyAwarder calls `.consider` only when a persisted trophy row moves from
# one catch to another, and only when the awarder run was triggered by saving
# a catch (`trigger`). Holder changes from moderation (a report filed or
# cleared, `Trophy#revoke!`), deletion, a species move or
# `rake trophies:reevaluate_private` pass a fish id instead and never get here.
#
# A real new record, all of:
#   1. the catch that was saved is the new holder;
#   2. the previous holder's catch still competes (Catch.can_hold_trophy, with
#      the category's measurement and a photo), so a record handed over
#      because the old one went private or under review does not count;
#   3. the new catch's measurement is strictly greater (a tie is no record);
#   4. the two catches belong to different anglers;
#   5. no block stands between them, in either direction;
#   6. the trophy_beaten_notice flag is on for the previous holder.
#
# The job is delayed (TrophyBeatenNoticeJob::DELAY) so photo moderation of the
# new catch runs first; the job re-checks that the record still stands.
# Only ids go into the job: no names, measurements or locations.
class TrophyBeatenNotice
  FLAG = :trophy_beaten_notice

  # `previous_catch` and `trigger` are both Catches (TrophyAwarder never calls
  # this without them).
  def self.consider(trophy:, previous_catch:, trigger:)
    new(trophy, previous_catch, trigger).consider
  end

  def initialize(trophy, previous_catch, trigger)
    @trophy = trophy
    @previous = previous_catch
    @trigger = trigger
  end

  def consider
    return unless real_new_record?

    trophy_id = @trophy.id
    previous_catch_id = @previous.id
    ActiveRecord.after_all_transactions_commit do
      TrophyBeatenNoticeJob.set(wait: TrophyBeatenNoticeJob::DELAY).perform_later(trophy_id, previous_catch_id)
    end
  end

  private

  def real_new_record?
    outscored_by_trigger? && notice_allowed?
  end

  # Rules 1-3: the saved catch took the row from a catch still competing, by
  # a strictly greater measurement.
  def outscored_by_trigger?
    @trophy.catch_id == @trigger.id && still_competing? && measure(@trophy.catch) > measure(@previous)
  end

  # Rules 4-6: the new holder is another angler, no block stands between
  # them, and the flag is on for the previous holder.
  def notice_allowed?
    holder = @trophy.catch
    holder.user_id != @previous.user_id &&
      !Block.between?(@previous.user, holder.user) &&
      FeatureFlag.enabled?(FLAG, @previous.user)
  end

  def still_competing?
    Catch.can_hold_trophy
         .where(id: @previous.id)
         .where.not(@trophy.category.to_sym => nil)
         .joins(:photo_attachment)
         .exists?
  end

  def measure(catch)
    catch.public_send(@trophy.category)
  end
end
