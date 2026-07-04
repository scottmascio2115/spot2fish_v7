# frozen_string_literal: true

# device_tokens was added for a push-notification feature that never shipped:
# no model, and nothing reads or writes the table. Its restricting foreign key
# to users is a landmine for account deletion, so drop it until push lands.
#
# if_exists: production dropped this table out-of-band (to stop the account-
# deletion FK crash) before this migration ran there, so the drop must be a
# no-op when the table is already gone.
class DropDeviceTokens < ActiveRecord::Migration[8.0]
  def change
    drop_table :device_tokens, if_exists: true do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token, null: false
      t.string :platform, default: 'ios', null: false
      t.datetime :last_seen_at
      t.timestamps
      t.index [:token], unique: true
      t.index %i[user_id token], unique: true
    end
  end
end
