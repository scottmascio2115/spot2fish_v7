# frozen_string_literal: true

# Whether a page shows shared/_share_recheck_note (S2F-172).
module ShareRecheckHelper
  # Only on a page's own fresh load: never on a request for a later page or for
  # a Turbo frame. The flag comes before ShareRecheck, so with it off nothing
  # is looked up or written.
  def share_recheck_due?
    return false if params[:page].present? || turbo_frame_request?
    return false unless FeatureFlag.enabled?(:share_recheck_note, current_user)

    ShareRecheck.new(current_user).due?
  end
end
