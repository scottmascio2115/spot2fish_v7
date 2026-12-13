# frozen_string_literal: true

# Which emails a member gets. `email_enrolled` is the global switch (false: no
# email of any kind); `email_opt_outs` lists the types they turned off one by
# one. A new email type is a new entry in TYPES, no migration.
#
# The writers are single atomic UPDATEs on this member's row, like
# HomeController#unsubscribe: no validations or callbacks, so a member whose
# record no longer validates can still opt out, and two requests at once
# cannot drop each other's entries.
module EmailPreferences
  extend ActiveSupport::Concern

  TYPES = %w[winback trophy_beaten].freeze

  included do
    # Signed one-click unsubscribe link (UnsubscribesController). No expiry: a
    # link in an old email must keep working. Resolved with find_by_token_for.
    generates_token_for :unsubscribe

    # Who a marketing broadcast may reach: real, still-enrolled people with an
    # address. House personas are `official` accounts with made-up mailboxes, so
    # they are left out; the founder is official too but is a real person.
    scope :marketing_recipients, lambda {
      real.where(email_enrolled: true).where.not(email: [nil, ''])
          .where.not(official: true, founder: false) # rubocop:disable Rails/WhereNotWithMultipleConditions -- NAND is the intent
    }
  end

  def email_type_enabled?(type)
    type = email_type!(type)
    email_enrolled != false && email_opt_outs.exclude?(type)
  end

  def opt_out_of_email!(type)
    type = email_type!(type)
    self.class.where(id: id).where.not('? = ANY(email_opt_outs)', type)
        .update_all(['email_opt_outs = array_append(email_opt_outs, ?::varchar), updated_at = ?', type, Time.current])
    refresh_email_preference(:email_opt_outs)
  end

  def opt_in_to_email!(type)
    type = email_type!(type)
    self.class.where(id: id).where('? = ANY(email_opt_outs)', type)
        .update_all(['email_opt_outs = array_remove(email_opt_outs, ?::varchar), updated_at = ?', type, Time.current])
    refresh_email_preference(:email_opt_outs)
  end

  def opt_out_of_all_email!
    self.class.where(id: id).update_all(email_enrolled: false, updated_at: Time.current)
    refresh_email_preference(:email_enrolled)
  end

  private

  def email_type!(type)
    name = type.to_s
    raise ArgumentError, "unknown email type: #{type.inspect}" unless TYPES.include?(name)

    name
  end

  def refresh_email_preference(column)
    self[column] = self.class.where(id: id).pick(column)
    clear_attribute_changes([column])
  end
end
