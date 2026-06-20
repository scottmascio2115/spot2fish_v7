# frozen_string_literal: true

# Behavior for the automated end-to-end smoke-test accounts: scoping them out of
# every public surface (Discover spots, "people to follow") so their throwaway
# content never reaches real anglers, and purging that content. See
# Users::SessionsController#smoke_login_bypass? and `rake smoke_test:*`.
module SmokeAccount
  extend ActiveSupport::Concern

  CONTENT_ASSOCIATIONS = %i[posts catches comments likes].freeze

  included do
    scope :smoke_accounts, -> { where(smoke_test: true) }
    scope :real, -> { where(smoke_test: false) }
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

  # spots is a has_many :through, so destroy the Spot records themselves (which
  # cascades user_spots) rather than just unlinking the join rows.
  def destroy_owned_spots
    owned = spots.to_a
    owned.each(&:destroy!)
    owned.size
  end
end
