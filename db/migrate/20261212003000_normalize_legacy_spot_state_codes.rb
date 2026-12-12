# frozen_string_literal: true

# Spot#state holds full state names ("Florida"). Rows written before the model
# normalized it still hold two-letter codes ("FL", "tx", " ca "), and every
# query the app writes for them misses: `where(state: 'CA')` is itself
# normalized to 'California', so a public spot stored as "CA" is listed in the
# /fishing-spots directory under a "CA" heading whose state hub is a 404, and
# never under California. `rake spots:normalize_states` fixed that only when
# somebody ran it; this does it in the release.
#
# CHANGES: on every spot whose state is a two-letter US code (any case, spaces
# around it), `state` becomes the full name and `updated_at` moves to now.
# Nothing else is written, and no other row is touched: full names, other
# two-letter values ("QC", "ZZ"), blanks and NULLs stay as they are. Slugs are
# not regenerated, so every public URL stays what it was.
#
# Raw SQL on purpose. Through the model, `update_column`, `update_all` and
# `where` all pass the value through the same normalization, so the legacy
# rows cannot even be selected by their code.
#
# Safe unattended: batches of BATCH_SIZE rows a statement, each committed on
# its own (no DDL transaction), so row locks are held briefly; running it
# again finds nothing to do. The new `updated_at` changes the cache keys and
# ETags of the public spot pages, which are digests of the listed rows
# (BasePublicController#listed_rows_digest), so no stale copy outlives it.
#
# `down` does nothing: the codes are not recorded, and the previous release
# reads full names (it writes them itself).
class NormalizeLegacySpotStateCodes < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  BATCH_SIZE = 1_000
  # Trimmed and upper-cased, as UsStates.expand reads a value.
  CODE = "UPPER(REGEXP_REPLACE(spots.state, '^\\s+|\\s+$', '', 'g'))"

  def up
    total = 0
    loop do
      batch = exec_update(update_batch_sql)
      total += batch
      break if batch < BATCH_SIZE
    end
    say "spots: rewrote #{total} legacy two-letter state code(s) to full names"
  end

  def down; end

  private

  def update_batch_sql
    names = UsStates::NAMES_BY_CODE
    pairs = names.map { |code, name| "(#{connection.quote(code)}, #{connection.quote(name)})" }.join(', ')
    codes = names.keys.map { |code| connection.quote(code) }.join(', ')
    legacy = "SELECT id FROM spots WHERE #{CODE} IN (#{codes}) ORDER BY id LIMIT #{BATCH_SIZE}"

    "UPDATE spots SET state = names.name, updated_at = NOW() " \
      "FROM (VALUES #{pairs}) AS names (code, name) " \
      "WHERE spots.id = ANY (ARRAY(#{legacy})) AND #{CODE} = names.code"
  end
end
