# frozen_string_literal: true

# APNs device tokens for the iOS app (re-created now that push actually
# ships — the earlier orphan table was dropped in DropDeviceTokens). The token
# is globally unique: a device follows whoever is signed in on it, and User
# cascades device_tokens on destroy so account deletion can't be blocked.
class CreateDeviceTokens < ActiveRecord::Migration[8.0]
  def change
    create_table :device_tokens do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token, null: false
      t.string :platform, default: 'ios', null: false
      t.datetime :last_seen_at
      t.timestamps
    end
    add_index :device_tokens, :token, unique: true, if_not_exists: true
  end
end
