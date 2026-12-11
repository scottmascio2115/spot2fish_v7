# frozen_string_literal: true

# Development-only helper to sign in without a password.
# Routes are only mounted in the development environment (see config/routes.rb).
class DevSessionsController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!
  # No CSRF: it's a passwordless dev backdoor, and the iOS shell's parallel
  # tab loads race session cookies at launch, making form tokens unreliable
  # (see Users::SessionsController#verify_authenticity_token).
  skip_forgery_protection

  def create
    return head(:forbidden) unless Rails.env.development?

    user = params[:admin].present? ? find_or_create_admin : find_or_create_user
    make_signable(user)
    # Set the remember cookie so dev builds of the iOS app stay signed in
    # across cold starts, matching the real native login flow. Devise's
    # rememberable hook sets the cookie when the attribute is truthy at sign-in.
    user.remember_me = true
    sign_in(user)
    redirect_to after_sign_in_path_for(user), notice: "Signed in as #{user.email} (#{user.admin? ? 'admin' : 'user'})"
  end

  private

  def make_signable(user)
    user.update!(agreed_to_terms: true) unless user.agreed_to_terms?
    # A locked account can't be signed in even by `sign_in` (Devise signs it
    # straight back out), so wrong-password testing in dev would otherwise
    # break quick-login — and every iOS UI test — for 30 minutes.
    user.unlock_access! if user.access_locked?
  end

  def find_or_create_admin
    User.where(admin: true).first || create_dev_user('admin@spot2fish.com', admin: true)
  end

  def find_or_create_user
    User.where(admin: false).first || create_dev_user('user@spot2fish.com', admin: false)
  end

  def create_dev_user(email, admin:)
    User.create!(
      email: email,
      password: 'password',
      admin: admin,
      agreed_to_terms: true,
      birthdate: Date.new(1990, 1, 1),
      confirmed_at: Time.current
    )
  end
end
