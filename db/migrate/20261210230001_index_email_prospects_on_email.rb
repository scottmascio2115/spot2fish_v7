# frozen_string_literal: true

# Lookup index (deliberately NOT unique — uniqueness is proposed separately,
# behind a production preflight). Used by HomeController's
# EmailProspect.find_or_create_by(email:), the model's uniqueness-validation
# SELECT, and IosAnnouncementBroadcast's prospect scope.
# Built concurrently, so it takes no write lock and cannot fail on dirty data.
class IndexEmailProspectsOnEmail < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  # Safe to run again: a valid index is left alone, and an INVALID one left by
  # an interrupted build is dropped and rebuilt (`if_not_exists` alone would
  # accept it and record the migration as done).
  def up
    build_lookup_index :email_prospects, :email
  end

  def down
    remove_index :email_prospects, :email, algorithm: :concurrently, if_exists: true
  end
end
