# frozen_string_literal: true

# Fans a notification out to a user's registered iOS devices. No-op for users
# without device tokens — i.e. everyone who hasn't installed the app and
# granted notification permission — so callers can fire unconditionally.
# `url` is an app-relative path ("/posts/42"); the iOS shell resolves it
# against its base URL when the notification is tapped.
class PushNotifier
  def self.notify(user, title:, body:, url: nil)
    return unless user
    return unless user.device_tokens.exists?

    SendPushNotificationJob.perform_later(user.id, title, body, url)
  end
end
