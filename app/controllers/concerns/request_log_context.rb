# frozen_string_literal: true

# Adds who made the request to the request log line (lib/structured_log.rb),
# as an opaque reference only: a keyed hash of the member's id, never the id,
# email or name.
#
# Reads the id Warden already keeps in the session, and only when the request
# loaded the session itself: no query, no session load and no cookie for a
# request that never looked at who is signed in.
module RequestLogContext
  extend ActiveSupport::Concern

  WARDEN_SESSION_KEY = 'warden.user.user.key'

  private

  def append_info_to_payload(payload)
    super
    payload[:user_ref] = StructuredLog.user_ref(signed_in_member_id)
  rescue StandardError
    # The log line just goes without a member reference.
    nil
  end

  def signed_in_member_id
    return unless request.session.loaded?

    Array(request.session[WARDEN_SESSION_KEY]).dig(0, 0)
  end
end
