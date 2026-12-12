# frozen_string_literal: true

# The public /fishing-spots state and city hubs (PublicSpotsController) filter
# Spot.publicly_listed by state, and by state + city; the marketing page and
# the hub lookups pluck DISTINCT state/city. Non-unique lookup index.
class IndexSpotsOnStateAndCity < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  # Safe to run again: a valid index is left alone, and an INVALID one left by
  # an interrupted build is dropped and rebuilt (`if_not_exists` alone would
  # accept it and record the migration as done).
  def up
    build_lookup_index :spots, %i[state city]
  end

  def down
    remove_index :spots, %i[state city], algorithm: :concurrently, if_exists: true
  end
end
