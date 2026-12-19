# frozen_string_literal: true

# Behavior for the automated end-to-end smoke-test accounts: scoping them out of
# every public surface (Discover spots, "people to follow") so their throwaway
# content never reaches real anglers, and purging that content. See
# Users::SessionsController#smoke_login_bypass? and `rake smoke_test:*`.
module SmokeAccount
  extend ActiveSupport::Concern

  CONTENT_ASSOCIATIONS = %i[posts catches comments likes spot_reports].freeze

  included do
    scope :smoke_accounts, -> { where(smoke_test: true) }
    scope :real, -> { where(smoke_test: false) }
    # The throwaway accounts the smoke suite's sign-up check creates: flagged
    # AND on the reserved address pattern. The SQL LIKE narrows; the constraint
    # with the exact pattern is the regex (16 hex digits, nothing else).
    scope :smoke_signups, lambda {
      smoke_accounts.where('email LIKE ?', SmokeGate::SIGNUP_EMAIL_LIKE).where('email ~ ?', SmokeGate::SIGNUP_EMAIL_SQL)
    }

    # A reserved sign-up address can only ever belong to a flagged smoke
    # account. Users::RegistrationsController sets the flag when the request
    # carries the smoke token; everyone else who types such an address is
    # turned away here, so the pattern never names a real person's account.
    validate :smoke_signup_address_is_flagged, on: :create
  end

  # Deletes everything this smoke account has created, leaving the account itself
  # intact. No-op (and safe) for any non-smoke account. Idempotent. Returns a
  # hash of how many of each record type were removed.
  def purge_smoke_content!
    return {} unless smoke_test?

    transaction do
      CONTENT_ASSOCIATIONS.index_with { |assoc| public_send(assoc).destroy_all.size }
                          .merge(spots: destroy_owned_spots)
    end
  end

  private

  def smoke_signup_address_is_flagged
    return if smoke_test? || !SmokeGate.signup_email?(email)

    errors.add(:email, 'is reserved')
  end

  # spots is a has_many :through, so destroy the Spot records themselves (which
  # cascades user_spots) rather than just unlinking the join rows.
  def destroy_owned_spots
    owned = spots.to_a
    owned.each(&:destroy!)
    owned.size
  end
end
