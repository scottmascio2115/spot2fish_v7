# frozen_string_literal: true

# EmailProspect validates email presence and uniqueness, but only the model
# enforced either, so two concurrent unsubscribe requests could both insert.
# The unique index supersedes the plain lookup index, which is then dropped.
#
# Safe to run unattended on a database that already breaks either rule.
#
# DELETES:
#   * every email_prospects row with a NULL email (nothing to send to, nothing
#     to match an unsubscribe against);
#   * for each email held by more than one row (exact, case-sensitive match —
#     the same comparison the index makes), every row except the one with the
#     lowest id.
#
# Unlike the join tables, duplicate prospects can differ in columns that
# matter, so before the extra rows go their state is folded into the survivor:
#   * email_enrolled: false if ANY copy was unsubscribed — an opt-out is never
#     lost to a re-import of the same address;
#   * ios_announcement_sent_at: the earliest non-NULL value — if any copy was
#     already sent the announcement, the survivor is not sent it again.
# The survivor keeps its own id and created_at (it is the first row written).
#
# Not reversible for the deleted rows: `down` restores the plain index and
# makes the column nullable again.
class AddUniqueIndexToEmailProspectsEmail < ActiveRecord::Migration[8.0]
  include DbIntegrity::SafeConstraints

  disable_ddl_transaction!

  UNIQUE_NAME = 'index_email_prospects_on_email_unique'
  LOOKUP_NAME = 'index_email_prospects_on_email'

  # One statement, so a survivor is never left without the merged flags.
  MERGE_DUPLICATES_SQL = <<~SQL.squish
    WITH dupes AS (
      SELECT email, MIN(id) AS keep_id, BOOL_AND(email_enrolled) AS enrolled,
             MIN(ios_announcement_sent_at) AS sent_at
      FROM email_prospects WHERE email IS NOT NULL
      GROUP BY email HAVING COUNT(*) > 1
      LIMIT #{BATCH_SIZE}
    ), merged AS (
      UPDATE email_prospects SET email_enrolled = dupes.enrolled, ios_announcement_sent_at = dupes.sent_at
      FROM dupes WHERE email_prospects.id = dupes.keep_id
    )
    DELETE FROM email_prospects USING dupes
    WHERE email_prospects.email = dupes.email AND email_prospects.id <> dupes.keep_id
  SQL

  def up
    enforce_not_null(:email_prospects, :email, key: 'id')
    build_unique_index(:email_prospects, :email, name: UNIQUE_NAME) { merge_duplicates }
    remove_index :email_prospects, name: LOOKUP_NAME, algorithm: :concurrently, if_exists: true
  end

  def down
    drop_invalid_index(:email_prospects, LOOKUP_NAME)
    add_index :email_prospects, :email, name: LOOKUP_NAME, algorithm: :concurrently, if_not_exists: true
    remove_index :email_prospects, name: UNIQUE_NAME, algorithm: :concurrently, if_exists: true
    change_column_null :email_prospects, :email, true
  end

  private

  def merge_duplicates
    removed = 0
    loop do
      batch = connection.exec_delete(MERGE_DUPLICATES_SQL)
      removed += batch
      break if batch.zero?
    end
    say "email_prospects: removed #{removed} row(s) duplicating (email), after merging their flags into the kept row"
  end
end
