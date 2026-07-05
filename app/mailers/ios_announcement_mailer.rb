# frozen_string_literal: true

# One-off broadcast announcing the Spot2Fish iOS app on the App Store. Leads with
# a QR code (scan to open the App Store listing) plus a tappable button, then
# recaps the app's features. Sent in bulk via the `email:ios_announcement` rake
# task (IosAnnouncementBroadcast, one shared SMTP connection to enrolled users
# AND email prospects), or previewed to an admin from the dashboard.
#
# Recipients are passed as explicit email/name because prospects (leads) are not
# Users and have no name — nameless recipients get a generic greeting.
class IosAnnouncementMailer < ApplicationMailer
  APP_STORE_URL = 'https://apps.apple.com/app/id1014977861'

  def announce(email:, name: nil)
    @name = name
    @app_store_url = APP_STORE_URL
    # Embed images inline (CID) so they render without a configured asset_host.
    attachments.inline['logo_black.png']   = Rails.root.join('app/assets/images/logo_black.png').read
    attachments.inline['app_store_qr.png'] = Rails.root.join('app/assets/images/app_store_qr.png').read
    mail(to: email, subject: '🎣 Spot2Fish is now on iPhone — get the app')
  end
end

# IosAnnouncementMailer.announce(email: 'you@example.com', name: 'You').deliver_now
