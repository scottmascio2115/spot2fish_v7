---
name: check
description: Run the full convergence gate (tests + lint + security + JS) before declaring work done. Use after finishing any change.
---

# Check — the one green signal

```bash
bin/verify
```

Fail-fast, single exit code: `bin/app-map --check` → `bin/rspec` → `bin/rubocop` → `bin/lint` → `bundle exec brakeman -q --no-pager` → `yarn test`. **Green here == done.** Don't hand-roll the sequence. It takes about 11 minutes, so run it once, at the end.

While iterating use `bin/verify --fast` (app map check, rubocop on changed files, and the specs `bin/spec-for` maps to your change, browser specs skipped). It is never a substitute for the full run before hand-off, except in the feature loop: there no agent runs the full `bin/verify` (Scott, 2026-12-14) because CI runs it on every push and `CI gate` on the head is the full gate (`docs/agent_workflow.md` step 3).

## Individual gates

```bash
bin/app-map --check # every app/lib/spec file belongs to a feature in docs/app_map.yml
bin/rubocop          # lint; add -a to autocorrect safe cops
bin/lint             # erb_lint, ESLint (yarn lint), tsc over e2e (yarn typecheck), bin/migration-guard
bin/rspec            # Ruby tests
yarn test            # Vitest
bundle exec brakeman -q --no-pager   # security scan
```

Note: `bin/brakeman` (the binstub) forces `--ensure-latest` and exits non-zero when a newer Brakeman release exists — a version check, not a finding. For a deterministic gate always use `bundle exec brakeman` as above.

## Fixing findings

- Rubocop: prefer autocorrect; only add `rubocop:disable` with a reason, and keep `.rubocop.yml` edits out of feature PRs.
- `bin/lint`: `bundle exec erb_lint --lint-all -a` and `yarn lint --fix` autocorrect the mechanical findings. What each rule is for: `docs/engineering_principles.md`.
- Brakeman: fix the finding rather than adding to the ignore file unless it's a confirmed false positive.
