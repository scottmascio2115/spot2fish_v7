# frozen_string_literal: true

# Signed unsubscribe link: /unsubscribe?token=<t>&type=<type>, where <t> is
# User#generate_token_for(:unsubscribe). Signed-out email recipients use it, so
# sign-in and the terms check are skipped on purpose.
#
# GET only shows what will stop: mail scanners prefetch links, so it never
# writes. POST opts out; it is also the RFC 8058 one-click request a mail
# provider sends with no session and no CSRF token, so forgery protection is
# off for it and the signed token is the credential. A known type opts out of
# that type only; no type or an unknown one opts out of all email.
#
# The token stays in the query string, never the path: Sentry
# (send_default_pii off, config/initializers/sentry.rb) and StructuredLog drop
# query strings, and Referrer-Policy keeps it out of any link's Referer.
class UnsubscribesController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!
  skip_forgery_protection only: :create
  layout 'home'

  TYPE_DESCRIPTIONS = {
    'winback' => 'reminders about your saved spots and catches',
    'trophy_beaten' => 'notices when another angler beats your trophy record'
  }.freeze
  ALL_EMAIL = 'all Spot2Fish emails'

  before_action :no_referrer
  before_action :set_member

  def show; end

  def create
    if email_type
      @member.opt_out_of_email!(email_type)
    else
      @member.opt_out_of_all_email!
    end
  end

  private

  def no_referrer
    response.headers['Referrer-Policy'] = 'no-referrer'
  end

  def set_member
    token = params[:token]
    @member = User.find_by_token_for(:unsubscribe, token) if token.is_a?(String) && token.present?
    return render(:invalid, status: :not_found) unless @member

    @stops = email_type ? TYPE_DESCRIPTIONS.fetch(email_type) : ALL_EMAIL
  end

  def email_type
    type = params[:type]
    type if EmailPreferences::TYPES.include?(type)
  end
end
