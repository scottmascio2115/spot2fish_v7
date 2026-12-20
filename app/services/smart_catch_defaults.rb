# frozen_string_literal: true

# What "Log a catch" opens with (S2F-100, flag smart_catch_form), read from the
# angler's own catches and spots only: never another angler's catch, even at a
# shared, co-owned or public spot. Four fixed queries, however many spots and
# catches the angler has.
class SmartCatchDefaults
  USUAL_LIMIT = 5

  def initialize(user, now: Time.current)
    @user = user
    @now = now
  end

  # The angler's most-caught species, most first, ties by name. Every own
  # catch counts (private, public, bite mode); one catch is enough.
  def usual_fish_ids
    @user.catches.joins(:fish).group('fishes.id', 'fishes.name')
         .order(Arel.sql('COUNT(*) DESC'), 'fishes.name ASC')
         .limit(USUAL_LIMIT).pluck('fishes.id')
  end

  # The spot of the angler's newest catch (by caught_at, then id) inside the
  # bait window, while they still own it. Only that single catch counts: a
  # newest catch without a spot preselects nothing.
  def recent_spot
    spot_id = @user.catches.where(caught_at: (@now - BiteModeSession::BAIT_WINDOW)..@now)
                   .order(caught_at: :desc, id: :desc).pick(:spot_id)
    @user.spots.find_by(id: spot_id) if spot_id
  end

  # { spot_id => bait } for the angler's own spots (the one bait rule,
  # BiteModeSession.recent_baits). There is no session here, so only the
  # 12-hour window applies.
  def recent_baits
    BiteModeSession.recent_baits(@user, @user.spots.select(:id), since: @now)
  end
end
