# frozen_string_literal: true

# Adds Devise :confirmable columns so new self-service accounts must verify their
# email before they're usable — a key defense against bot/throwaway-email signups.
class AddConfirmableToUsers < ActiveRecord::Migration[8.0]
  def up
    # Guarded so the migration is safe on databases where Devise confirmable
    # columns/index already exist (e.g. a legacy schema carried over from an
    # earlier incarnation of the app).
    add_column :users, :confirmation_token, :string unless column_exists?(:users, :confirmation_token)
    add_column :users, :confirmed_at, :datetime unless column_exists?(:users, :confirmed_at)
    add_column :users, :confirmation_sent_at, :datetime unless column_exists?(:users, :confirmation_sent_at)
    add_column :users, :unconfirmed_email, :string unless column_exists?(:users, :unconfirmed_email)
    add_index :users, :confirmation_token, unique: true unless index_exists?(:users, :confirmation_token)

    # Treat every existing account as already confirmed so enabling :confirmable
    # doesn't lock out current users.
    User.reset_column_information
    User.where(confirmed_at: nil).update_all(confirmed_at: Time.current)
  end

  def down
    remove_index :users, :confirmation_token
    remove_columns :users, :confirmation_token, :confirmed_at, :confirmation_sent_at, :unconfirmed_email
  end
end
