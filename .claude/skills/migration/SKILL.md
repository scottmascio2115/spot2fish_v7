---
name: migration
description: Schema and data-change workflow — writing migrations, backfills, and rake tasks the house way. Use when adding/altering columns, indexes, or backfilling data.
---

# Migrations & backfills

```bash
bin/rails generate migration AddFooToBars foo:string
bin/rails db:migrate            # then check the schema.rb diff before committing
bin/rails db:rollback           # verify reversibility of new migrations
```

- `# frozen_string_literal: true` atop the file; commit `db/schema.rb` with the migration.
- Prefer reversible `change`; use `up`/`down` when a backfill is involved.
- Indexes on existing tables: `include DbIntegrity::SafeConstraints`, `disable_ddl_transaction!`, and `build_lookup_index :table, :column` (or `build_unique_index`). They build concurrently and drop and rebuild an INVALID index left by an interrupted build; a bare `add_index ..., if_not_exists: true` accepts the invalid one and records the migration as done.
- `ALTER TABLE` on an existing table (add/remove column, add/validate a key): wrap it in `with_lock_retries { ... }` (same module, also needs `disable_ddl_transaction!`) and pass `if_not_exists:` / `if_exists:`. It waits a few seconds for the lock and retries instead of queueing traffic behind a long-running query. The Upgrade path check fails a migration that takes such a lock with no `lock_timeout`.

## Backfills: migration vs. rake task

**In the migration** when the new code path needs the data immediately (deploy is broken without it) and the set is small/fast. Pattern — see `db/migrate/20260702000001_index_and_backfill_post_link_provider.rb`:

```ruby
Model.reset_column_information
Model.where(...).find_each { |r| r.update_column(:col, ...) }
```

`update_column` skips validations/callbacks deliberately — don't fire moderation, geocoding, or mailers from a migration.

**As a rake task** (`lib/tasks/*.rake`) when it's slow, hits external services, or may need re-running. House rules, per `spots:backfill_locations`:

- **Idempotent** — scope to rows still missing the value, safe to run twice.
- **Throttled** if it calls out (Nominatim etc.): `sleep` between calls, `SLEEP` env override.
- Print progress (`[i/total]`) and use `find_each`, never `each`.

## Ordering gotchas

- Spot SEO: backfill **locations before slugs** (`spots:backfill_locations` → `spot_slugs`) — slugs derive from geocoded city/state.
- New feed-relevant columns usually need an index (the feed queries platform-wide pools).
