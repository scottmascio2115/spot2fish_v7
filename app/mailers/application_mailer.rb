# frozen_string_literal: true

class ApplicationMailer < ActionMailer::Base
  default from: 'scott@spot2fish.com'
  layout 'mailer'

  private

  # Signed one-click unsubscribe for an email addressed to one member: sets
  # @unsubscribe_url (the footer's link, layouts/_email_footer) and the RFC 8058
  # List-Unsubscribe headers. Call it before `mail`.
  #
  # type: nil opts out of all email and is the legacy footer's switch: only
  # when signed_unsubscribe is on for the recipient (otherwise the footer keeps
  # its /email_enroll link). A typed email (EmailPreferences::TYPES) always
  # carries its own opt-out; an unknown type raises ArgumentError.
  def unsubscribable(user, type: nil)
    return unless type ? email_type!(type) : FeatureFlag.enabled?(:signed_unsubscribe, user)

    @unsubscribe_url = signed_unsubscribe_url(user, type&.to_s)
    headers['List-Unsubscribe'] = "<#{@unsubscribe_url}>"
    headers['List-Unsubscribe-Post'] = 'List-Unsubscribe=One-Click'
  end

  # The token travels in the query string only (UnsubscribesController).
  def signed_unsubscribe_url(user, type)
    site = URI.parse(Rails.configuration.x.mailer_site_url)
    unsubscribe_url(token: user.generate_token_for(:unsubscribe), type:,
                    host: site.host, port: site.port, protocol: site.scheme)
  end

  def email_type!(type)
    return true if EmailPreferences::TYPES.include?(type.to_s)

    raise ArgumentError, "unknown email type: #{type.inspect}"
  end
end
