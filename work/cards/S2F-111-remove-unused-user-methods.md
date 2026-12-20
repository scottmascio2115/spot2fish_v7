---
id: S2F-111
title: Remove three unused User methods (official_accounts, liked?, angler_details?)
status: released
idea: I-073
branch: card/S2F-111-unused-user-methods
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: [gate_integrity]   # deletes test examples; Scott approved 2026-12-19 ("sure", via project chat)
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 355
---

## Why
Dead code in app/models/user.rb: `User.official_accounts`, `#liked?` (one query per call, an N+1 trap) and `#angler_details?` have no callers in app, lib, config, script, ios, docs or e2e. Idea I-073.

## Acceptance criteria
1. The three methods are gone and nothing calls them.
   Verify: unit: spec/models/user_spec.rb, spec/models/user_profile_spec.rb green; grep finds no callers
2. The feed like system specs still prove the like was saved.
   Verify: e2e/system: spec/system/feed_spec.rb like examples (Like.exists?)

## Design decisions
- Delete the two model examples for the removed methods (Scott approved deleting them).
- Keep `scope :official` and `#follow_official_accounts`.

## Out of scope
- Other User cleanup.

## Notes for the developer
- user.rb is in the auth risk area: expect a higher tier from bin/risk-score.

## Log
- 2026-12-19 orchestrator: created from I-073 after Scott's approval; developed by orchestrator. Model + job specs green (46), rubocop clean.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/355
- Red first: none. This removes dead code and adds no behaviour, so no new test. The two deleted model examples covered only the removed methods (Scott approved deleting them).
- Checks: rubocop clean on the 3 files; spec/models/user_spec.rb, user_profile_spec.rb, spec/jobs/connect_new_angler_job_spec.rb green (46); feed_spec.rb like examples run on CI (system).

## Review
History: round 1 (this one).

Verdict: changes
Reviewed: `git diff 1625254f 37907b70` (main 1625254f2a30c44f4829235cba774114384d820a, head 37907b70f3e3b6202add3a202a2962c1b448fa28; merge-base = main). One commit, 3 files: app/models/user.rb, spec/models/user_profile_spec.rb, spec/system/feed_spec.rb.

Checked and fine: the three methods are gone and `git grep` over the whole tree outside `work/` (app, views, helpers, jbuilder, Stimulus, lib, config, script, ios, e2e, docs/app_map.yml, config/mutation.yml) finds no `official_accounts` (other than `follow_official_accounts`), `liked?` or `angler_details` reference, and no `send`/`try` of them. `scope :official` and `#follow_official_accounts` and their examples in spec/models/user_spec.rb:95-126 are kept. The only deleted tests are the two examples named in the card (user_profile_spec.rb `#angler_details?` and `#liked?`); nothing else was deleted, skipped or loosened. The two feed_spec.rb lines (292-295, 348-351) keep the same assertion strength (`Like.exists?(user:, likeable:)` is what `liked?` did). Locally: user_spec + user_profile_spec 39 examples, 0 failures; rubocop clean; `bin/app-map --check` OK. feed_spec.rb could not run here (ChromeDriver/Chrome version mismatch in this sandbox), so the CI run is its only proof.

Findings:
1. work/cards/S2F-111-remove-unused-user-methods.md: there is no `## Dev` section. `docs/agent_workflow.md:351` and review check 11 require one with the PR link, the quick checks that passed and a `Red first:` list. Done looks like: a `## Dev` section with PR 355, the checks run, and a `Red first:` line saying explicitly that there are no new tests (deletion only; the two feed_spec.rb lines are rewritten assertions that pass before and after the change, so they have no red step).

Not a finding, but needed before gate 2: `CI gate` on 37907b70 is `in_progress`, not green. It must be green on the head before the card moves on, and it is the only run of the two changed feed_spec.rb examples.

Hard stop: `gate_integrity` stays (deleted test examples), whatever this verdict says. The card says Scott approved on 2026-12-19, but work/decisions.md has only the judge's needs-scott entry (line 369) and no recorded approval. The person clearing the hard stop should check against Scott's own words that his "sure" answered this question, and write it down in work/decisions.md.

Optional:
- AC1's Verify line names spec/models/user_spec.rb, but both deleted examples were in spec/models/user_profile_spec.rb. Both files are green, so this is only wording.

Review-only principles: 1 ok · 2 n/a · 3 n/a (no disables) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (no new tests; the rewritten assertions check the saved Like row directly, not through a stub) · 10 ok (no new way to see or act on content) · 11 n/a · 12 ok (commit message names no person)

## QA
History: 2026-12-19 QA attempt 1 on head 37907b70: pass.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Methods gone, nothing calls them | pass | Diff removes `self.official_accounts`, `#liked?`, `#angler_details?` from app/models/user.rb; `scope :official` and `#follow_official_accounts` kept. Grepped the whole repo (excluding node_modules, tmp, log, public, coverage, vendor) for `liked?`, `angler_details`, `official_accounts`: the only matches are `follow_official_accounts` (kept) and the idea and decision-log text in work/. spec/models/user_spec.rb + user_profile_spec.rb: 39 examples green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. Non-system specs mapped to user.rb (`bin/app-map specs`) + connect_new_angler_job_spec: 306 examples, 0 failures. |
| 2 | Feed like system specs still prove the like was saved | pass (CI) | spec/system/feed_spec.rb "likes a public spot in the feed" and "shows a followed angler's public catch and lets you like it" now assert `Like.exists?(user: me, likeable: x)`, plus the existing `likes.reload.count == 1`. Could not run them locally: Chrome 158 and chromedriver 147 don't match, and the proxy blocks the driver download. `RSpec (system)` on CI for 37907b70 passed. Semantics check in the test DB (rolled back): the new assertion is false before any like, false after another user likes the spot, false after `me` likes a different item, true after `me` likes the spot. So if the like were not saved, or were saved for the wrong user or item, the assertion would fail. |

Other checks: user.rb is not in config/mutation.yml (and the change only deletes code). No new dated records. `bin/verify --fast` passed. `bin/spec-for --no-system`: 427 RSpec examples + 23 Vitest, 0 failures. `CI gate` green on 37907b70 (Tests accompany code, RSpec (system), Playwright e2e all success). No tests added, nothing committed.
Note for the orchestrator (not a criterion): `hard_stop: [gate_integrity]` cites Scott's "sure" via project chat. The context QA received shows that "sure" only as coordinator-session background with no established author. Before gate 2, check that the approval for deleting the two examples came from Scott himself.

Verdict: pass

- 2026-12-19 orchestrator: review finding 1 (missing ## Dev) fixed; gate_integrity approval recorded in work/decisions.md (Scott, project chat 2026-12-19T14:53:58Z, "sure"). attempts.review: 1.

## Risk
History: round 1 (this one).

Verdict: auto_merge
Tier: medium. Structural points: 20 (auth: app/models/user.rb). 3 files, 34 lines.
Coverage: changed executable lines 0/0 (deletion only; 100.0%), tier needs 90%. Suite line coverage 97.77%.
Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 5412 examples, 0 failures, 63 pending. System specs (feed_spec.rb like examples) rely on CI.
CI gate on 37907b70: completed, success.
Gaps: none.
Hard stops: gate_integrity (deleted two model examples in spec/models/user_profile_spec.rb), cleared for this card only by Scott's own "sure" at 2026-12-19T14:53:58Z, logged in work/decisions.md. The script itself reported no hard stop.

## Release
- Scott merged PR 355 himself at 2026-12-19T18:08:31Z (merge c91b7459, before the planned 05:00Z slot), so no releaser merge.
- Post-deploy gate (smoke.yml) on c91b7459: success. Main has since shipped further releases (up to v239+) with their own healthy gates and watches, and no rollback.
- The orchestrator did not run a dedicated 30-min Sentry watch for this release, because it was merged while the orchestrator was idle.
