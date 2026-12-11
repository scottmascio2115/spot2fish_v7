# frozen_string_literal: true

# EmailProspect validates email uniqueness, but only the model enforced it, so
# two concurrent unsubscribe requests could both insert. The unique index
# supersedes the plain lookup index added earlier, which is then redundant.
#
# PREFLIGHT REQUIRED: this fails if duplicates exist. Run
# `rake db_integrity:preflight` against production first.
class AddUniqueIndexToEmailProspectsEmail < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  UNIQUE_NAME = 'index_email_prospects_on_email_unique'
  LOOKUP_NAME = 'index_email_prospects_on_email'

  def up
    add_index :email_prospects, :email, unique: true, name: UNIQUE_NAME,
                                        algorithm: :concurrently, if_not_exists: true
    remove_index :email_prospects, name: LOOKUP_NAME, algorithm: :concurrently, if_exists: true
  end

  def down
    add_index :email_prospects, :email, name: LOOKUP_NAME, algorithm: :concurrently, if_not_exists: true
    remove_index :email_prospects, name: UNIQUE_NAME, algorithm: :concurrently, if_exists: true
  end
end
