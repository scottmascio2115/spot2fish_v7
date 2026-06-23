# frozen_string_literal: true

# A catch no longer has to belong to a spot. Allow spot_id to be NULL and make
# the foreign key nullify on the spot's deletion so deleting a spot keeps its
# catches (now spot-less) rather than destroying them.
class MakeCatchSpotOptional < ActiveRecord::Migration[8.0]
  def up
    change_column_null :catches, :spot_id, true
    remove_foreign_key :catches, :spots
    add_foreign_key :catches, :spots, on_delete: :nullify
  end

  def down
    remove_foreign_key :catches, :spots
    add_foreign_key :catches, :spots
    change_column_null :catches, :spot_id, false
  end
end
