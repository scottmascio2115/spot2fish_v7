---
name: curate-feed
description: Review and refresh the seeded starter feed (personas, post pools, videos, public spots) via the starter-feed-curator subagent. Use when Scott runs /curate-feed or asks to freshen starter content.
disable-model-invocation: true
---

# Curate feed: keep starter content fresh and honest

`$ARGUMENTS`: `audit` (default, report only), `spots`, `posts`, `videos`, or `all`.

1. Spawn the `starter-feed-curator` subagent with the mode.
2. Show Scott the report path, spots added or flagged (with sources), and the verify results.
3. Scott reviews `git diff db/data/starter_feed/` and commits.

Hard rule: working-tree edits to `db/data/starter_feed/` only. Never seed or run tasks against production, never spend YouTube quota unless Scott asked, never commit.
