# frozen_string_literal: true

# Moderation tombstone: set when an admin removes a trophy this catch held, so
# TrophyAwarder stops re-awarding it. Null for every existing catch.
class AddTrophyRevokedAtToCatches < ActiveRecord::Migration[8.0]
  def change
    add_column :catches, :trophy_revoked_at, :datetime
  end
end
