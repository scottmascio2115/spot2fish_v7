# frozen_string_literal: true

# The time zone a catch was logged in (S2F-230), an IANA name such as
# "America/New_York": caught_at stays the moment, in UTC, and this says which
# day it was there. Null for every catch from before and for one logged without
# a zone, which are shown in UTC as they always were. No backfill: the zone of
# an old catch is not known.
#
# Safe on a live table: a nullable column without a default is metadata-only on
# Postgres. The ALTER waits a few seconds at most for its brief lock and tries
# again (DbIntegrity::SafeConstraints), and is a no-op on a re-run. Code still
# running the previous release never names the column.
class AddCaughtAtZoneToCatches < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  def up
    with_lock_retries { add_column :catches, :caught_at_zone, :string, if_not_exists: true }
  end

  def down
    with_lock_retries { remove_column :catches, :caught_at_zone, if_exists: true }
  end
end
