---
name: check
description: Run the full convergence gate (tests + lint + security + JS) before declaring work done. Use after finishing any change.
---

# Check — the one green signal

```bash
bin/verify
```

Fail-fast, single exit code: `bin/rspec` → `bin/rubocop` → `bundle exec brakeman -q --no-pager` → `yarn test`. **Green here == done.** Don't hand-roll the sequence.

## Individual gates

```bash
bin/rubocop          # lint; add -a to autocorrect safe cops
bin/rspec            # Ruby tests
yarn test            # Vitest
bundle exec brakeman -q --no-pager   # security scan
```

Note: `bin/brakeman` (the binstub) forces `--ensure-latest` and exits non-zero when a newer Brakeman release exists — a version check, not a finding. For a deterministic gate always use `bundle exec brakeman` as above.

## Fixing findings

- Rubocop: prefer autocorrect; only add `rubocop:disable` with a reason, and keep `.rubocop.yml` edits out of feature PRs.
- Brakeman: fix the finding rather than adding to the ignore file unless it's a confirmed false positive.
