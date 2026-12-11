# frozen_string_literal: true

# The public /fishing-spots state and city hubs (PublicSpotsController) filter
# Spot.publicly_listed by state, and by state + city; the marketing page and
# the hub lookups pluck DISTINCT state/city. Non-unique lookup index.
class IndexSpotsOnStateAndCity < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :spots, %i[state city], algorithm: :concurrently, if_not_exists: true
  end
end
