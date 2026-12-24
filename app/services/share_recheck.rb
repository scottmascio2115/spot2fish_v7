# frozen_string_literal: true

# Whether an angler is still to be asked to check which catches they share
# (S2F-172). Until the S2F-166 fix went live, unticking "Share this catch with
# your crew" left the catch public, and nothing records which catches that
# happened to. So anyone with a public catch from before the fix is due; edited
# or not makes no difference, because the failed unticking saved no change and
# never moved updated_at.
#
# users.share_recheck_done_at means "nothing more to tell this angler": they
# dismissed the note, or were found with no such catch. The second is safe for
# good: an old catch only becomes public again by the angler's own choice.
#
# Temporary: goes with the flag share_recheck_note (docs/feature_flags.yml).
class ShareRecheck
  # The release went live 2026-12-22 10:52:54 UTC; the rest covers the restart.
  FIXED_AT = Time.utc(2026, 12, 22, 11, 0)

  def initialize(user)
    @user = user
  end

  # At most one lookup, and one write the first time there is nothing to check.
  def due?
    return false if @user.share_recheck_done_at || @user.created_at >= FIXED_AT
    return true if @user.catches.shared_publicly.exists?(created_at: ...FIXED_AT)

    done!
    false
  end

  # update_column: no updated_at bump, no callbacks.
  def done!
    @user.update_column(:share_recheck_done_at, Time.current)
  end
end
