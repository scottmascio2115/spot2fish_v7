# frozen_string_literal: true

class HomeController < ApplicationController
  include SignupRef

  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!
  layout 'home'

  def index
    remember_signup_ref(params[:ref])
    @signup_resource ||= User.new
    @login_resource = User.new
  end

  # Unsubscribe form target (linked from every email footer). Matches the typed
  # address case-insensitively against members and prospects alike, and writes
  # the flag directly so a record that no longer validates can still opt out.
  def email
    address = unsubscribe_address
    return redirect_to(email_enroll_path, alert: 'Please enter your email address.') if address.blank?

    unsubscribe(address)
    flash[:notice] = 'You have successfully unsubscribed from our emails.'
    redirect_to root_path
  end

  def email_enroll; end

  private

  def unsubscribe_address
    raw = params[:email]
    raw.is_a?(String) ? raw.strip.downcase : nil
  end

  def unsubscribe(address)
    now = Time.current
    members = User.where('LOWER(email) = ?', address)
                  .update_all(email_enrolled: false, updated_at: now)
    prospects = EmailProspect.where('LOWER(email) = ?', address)
                             .update_all(email_enrolled: false, updated_at: now)
    return if members.positive? || prospects.positive?

    # Unknown address: keep it as an opted-out prospect so a later import or
    # sign-up list can't silently re-enrol it.
    EmailProspect.create(email: address, email_enrolled: false)
  rescue ActiveRecord::RecordNotUnique
    # A double-submit raced this request to the insert and the unique index
    # turned ours away. The address is on file either way: make sure it ends
    # up opted out.
    EmailProspect.where(email: address).update_all(email_enrolled: false, updated_at: now)
  end
end
