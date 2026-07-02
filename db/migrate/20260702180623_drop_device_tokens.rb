# frozen_string_literal: true

# device_tokens was added for a push-notification feature that never shipped:
# no model, and nothing reads or writes the table. Its restricting foreign key
# to users is a landmine for account deletion, so drop it until push lands.
class DropDeviceTokens < ActiveRecord::Migration[8.0]
  def change
    drop_table :device_tokens do |t|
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
