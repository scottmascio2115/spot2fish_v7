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

  # The feature flag that shows each type's switch on /me/edit, in TYPES order.
  # email_switch_types reads it for both the /me/edit Emails section and the
  # unsubscribe page's settings link, so the two cannot disagree.
  SWITCH_FLAGS = { 'winback' => :winback_email, 'trophy_beaten' => :trophy_beaten_notice }.freeze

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

  # The settings switches on /me/edit: { "winback" => "0" } turns that type off,
  # "1" turns it back on. Unknown types and other values are dropped, so a
  # forged key never reaches the column. Unlike the writers above, this only
  # sets the attribute: the profile form's normal update saves it, so a failed
  # validation re-renders the form with the switches as submitted.
  def email_preferences=(preferences)
    opt_outs = email_opt_outs.dup
    preferences.to_h.slice(*TYPES).each do |type, value|
      case value.to_s
      when '0' then opt_outs |= [type]
      when '1' then opt_outs -= [type]
      end
    end
    self.email_opt_outs = opt_outs
  end

  # Email types whose switch this member sees on /me/edit, in TYPES order. The
  # flags are asked about this member, so a signed-out unsubscribe page can use it.
  def email_switch_types
    SWITCH_FLAGS.select { |_type, flag| FeatureFlag.enabled?(flag, self) }.keys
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
