# frozen_string_literal: true

# Delivers one push to every iOS device a user has registered. Connections
# are built per job run — volume is low and long-lived HTTP/2 connections
# don't survive well inside web dynos. Tokens APNs reports as dead
# (BadDeviceToken/Unregistered) are pruned so we stop pushing to them.
# No-op unless APNs credentials are configured (see docs/ios_app.md).
#
# Not idempotent (a second run is a second notification on the phone), so it is
# never retried: every error is reported to Sentry and swallowed, exactly as
# before, which also means it never lands in the failed-jobs table.
class SendPushNotificationJob < ApplicationJob
  queue_as :default

  PRUNE_REASONS = %w[BadDeviceToken Unregistered].freeze

  def perform(user_id, title, body, url = nil)
    return unless self.class.configured?

    tokens = DeviceToken.where(user_id: user_id, platform: 'ios').to_a
    return if tokens.empty?

    push_all(tokens, title, body, url)
  rescue StandardError => e
    Sentry.capture_exception(e)
  end

  def self.configured?
    credentials.values_at(:p8_key, :key_id, :team_id, :bundle_id).all?(&:present?)
  end

  def self.credentials
    {
      p8_key: credential('APNS_P8_KEY', :p8_key),
      key_id: credential('APNS_KEY_ID', :key_id),
      team_id: credential('APNS_TEAM_ID', :team_id),
      bundle_id: credential('APNS_BUNDLE_ID', :bundle_id)
    }
  end

  def self.credential(env_key, credentials_key)
    ENV[env_key].presence || Rails.application.credentials.dig(:apns, credentials_key)
  end

  def self.build_connection
    Apnotic::Connection.new(
      auth_method: :token,
      cert_path: StringIO.new(credentials[:p8_key]),
      key_id: credentials[:key_id],
      team_id: credentials[:team_id],
      url: apns_url
    )
  end

  # Debug builds of the app get sandbox tokens; TestFlight/App Store builds
  # get production tokens.
  def self.apns_url
    if ENV['APNS_SANDBOX'].present?
      Apnotic::APPLE_DEVELOPMENT_SERVER_URL
    else
      Apnotic::APPLE_PRODUCTION_SERVER_URL
    end
  end

  private

  def push_all(tokens, title, body, url)
    connection = self.class.build_connection
    begin
      tokens.each { |device_token| deliver(connection, device_token, title, body, url) }
    ensure
      connection.close
    end
  end

  def deliver(connection, device_token, title, body, url)
    response = connection.push(build_notification(device_token.token, title, body, url))
    return if response.nil? || response.ok?

    reason = response.body.is_a?(Hash) ? response.body['reason'] : nil
    device_token.destroy if PRUNE_REASONS.include?(reason)
  end

  def build_notification(token, title, body, url)
    notification = Apnotic::Notification.new(token)
    notification.topic = self.class.credentials[:bundle_id]
    notification.alert = { title: title, body: body }
    notification.sound = 'default'
    notification.custom_payload = { url: url }.compact
    notification
  end
end
