# frozen_string_literal: true

# "Your spots are waiting": a one-time recap of a lapsed member's own logbook
# (WinbackRecap) with a button to log a catch. Who gets it is decided outside:
# WinbackAudience picks the members, and the sender (S2F-015's job, behind the
# winback_email flag) or the admin preview (S2F-013) calls this. The mailer
# neither checks the flag nor records winback_email_sent_at.
#
# Typed unsubscribe: the footer link and List-Unsubscribe headers opt the
# member out of win-back emails only (EmailPreferences type `winback`).
class WinbackMailer < ApplicationMailer
  def recap(user_id)
    @user = User.find(user_id)
    @recap = WinbackRecap.new(@user)
    @site_url = Rails.configuration.x.mailer_site_url
    # Embed the logo inline (CID) so it renders without a configured asset_host.
    attachments.inline['logo_black.png'] = Rails.root.join('app/assets/images/logo_black.png').read
    unsubscribable(@user, type: :winback)
    mail(to: @user.email, subject: '🎣 Your spots are waiting')
  end
end

# WinbackMailer.recap(1).deliver_now
