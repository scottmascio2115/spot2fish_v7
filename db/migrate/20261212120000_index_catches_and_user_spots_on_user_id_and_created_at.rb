# frozen_string_literal: true

# The win-back questions ("when was this angler's last catch or saved spot",
# "who was active in week W") filter on user_id and range on created_at.
# catches was indexed on (user_id, caught_at) and user_spots only on user_id,
# so both scanned. The single-column user_id indexes stay: dropping them is a
# separate change.
class IndexCatchesAndUserSpotsOnUserIdAndCreatedAt < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  # Safe to run again: a valid index is left alone, and an INVALID one left by
  # an interrupted build is dropped and rebuilt (`if_not_exists` alone would
  # accept it and record the migration as done).
  def up
    build_lookup_index :catches, %i[user_id created_at]
    build_lookup_index :user_spots, %i[user_id created_at]
  end

  def down
    remove_index :user_spots, %i[user_id created_at], algorithm: :concurrently, if_exists: true
    remove_index :catches, %i[user_id created_at], algorithm: :concurrently, if_exists: true
  end
end
