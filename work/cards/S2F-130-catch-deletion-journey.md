---
id: S2F-130
title: An end-to-end journey proves a deleted catch leaves the logbook, the crew feed and the Trophy Case
status: released
idea: I-092
branch: card/S2F-130-catch-deletion-journey
depends_on: [S2F-129]   # judge 2026-12-21: serialize e2e/journeys.spec.ts edits (129 -> 130 -> 131)
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-129, S2F-131]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, spot-privacy]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 387
---

## Why
Catch deletion has no browser test: `e2e/journeys.spec.ts` logs, shares and moderates
catches but never deletes one, and the request specs check only that the row count drops
(`spec/requests/catches_spec.rb` "DELETE /catches/:id destroys the catch"). The web delete
runs through a Turbo frame (Edit opens inside the logbook card, `catches/edit.html.erb`
"Delete catch" link with `data-turbo-method: delete`, answered by
`catches/destroy.turbo_stream.erb`), so a frame or stream regression ("Content missing", a
card that stays on screen, a public catch that lingers in a follower's feed or the Trophy
Case) would pass every check. Idea I-092, part (2). This card only adds tests: it pins
current behaviour.

## Acceptance criteria
1. An angler logs a public catch of their run's species; a follower sees it in
   `/feed?type=catches` and in the Trophy Case (`/trophies`).
   Verify: e2e: `e2e/journeys.spec.ts` "logbook: delete a catch, it leaves the logbook, the crew's feed and the Trophy Case" (setup step)
2. In the logbook (`/catches`) the angler clicks the catch card's Edit, then "Delete catch":
   the card disappears from the page without a full reload, the flash
   "Catch was successfully deleted." shows, no "Content missing" frame is left, and after a
   reload of `/catches` the catch is still gone.
   Verify: e2e: same journey (delete step) · integration: `spec/requests/catches_spec.rb` "DELETE /catches/:id as a turbo stream removes the catch's card and shows the deleted flash"
3. After the delete, the follower no longer sees the species in `/feed?type=catches` or
   `/trophies`, and the catch's old URL answers the follower and the owner with "Record not found".
   Verify: e2e: same journey (crew and old-URL steps) · integration: `spec/requests/catches_spec.rb` "GET /catches/:id of a deleted catch redirects with Record not found"
4. Deleting a catch deletes its trophies and likes.
   Verify: unit: `spec/models/catch_spec.rb` "destroys its trophies and likes when it is destroyed"
5. Another angler's DELETE of a catch that is not theirs (public or private) deletes nothing.
   Verify: integration: already pinned by `spec/routing/ownership_sweep_spec.rb` (catches); the developer confirms it still covers the private case and adds a `spec/requests/catches_spec.rb` example "refuses to delete another angler's private catch" only if it does not.

## Design decisions
- One new test in `e2e/journeys.spec.ts` inside `test.describe('angler journeys')`, with the
  title in criterion 1. Anglers from `seedAnglers(run, [{ key: 'angler' }, { key: 'crew', follows: ['angler'] }], { fish: true })`.
- Log the catch through the form, as the existing logbook journey does (species combobox,
  weight and length so it earns trophies, the `catch[public]` checkbox), with notes containing
  the run id so the card is found by `hasText`. No photo (photos are covered by the logbook
  journey and would add a moderation wait). If the logbook journey's `logCatch` closure is
  wanted here, lift it into a shared function in `e2e/journeys.spec.ts` or `e2e/support/journey.ts`
  without changing what the existing journey does.
- Delete through the web path a person uses: `/catches` -> the card's Edit (`#edit_catch_<id>`,
  opens in the card frame) -> "Delete catch". Register `page.once('dialog', (d) => d.accept())`
  before the click so the test still holds if a confirm is added later; do not assert that a
  dialog appears or does not appear.
- "Without a full reload": set a marker on `window` before the click and assert it survives
  the delete (same document), the way `e2e/gates/third_party.spec.ts` checks `sameDocument`.
- Use `expectFlash` and `expectNoBrokenFrame` from `e2e/support/journey.ts`.
- The turbo-stream request example sends `Accept: text/vnd.turbo-stream.html` and asserts the
  body has `<turbo-stream action="remove" target="catch_<id>">` and the flash text.
- Destructive: journey projects only (`E2E_JOURNEYS=1`, CI e2e database); never in
  `e2e/pages.spec.ts`, `e2e/smoke.spec.ts` or other read-safe specs.
- If any criterion fails against current code, do not change app code and do not skip or
  weaken the step: record it under `## Dev` as a finding, set the card to `blocked`, and the
  refiner writes a fix card. Never delete or skip an existing test.

## Out of scope
- Adding a confirm dialog to "Delete catch" (see finding below; a product card, not this one).
- Native (`:app` variant) catch deletion (`refresh_or_redirect_to` path); request-level native
  behaviour is in `spec/requests/hotwire_native_spec.rb`.
- Bite-mode undo (already journeyed), any `app/` change, `e2e/route_coverage.yml`, `.github/`,
  `bin/verify`, gate scripts, `.claude/`.

## Notes for the developer
- Files: `e2e/journeys.spec.ts`, `spec/requests/catches_spec.rb`, `spec/models/catch_spec.rb`
  (all already mapped in `docs/app_map.yml`, feature `catches`).
- Code paths: `CatchesController#destroy` -> `refresh_or_respond_with_success` (web turbo_stream:
  `flash.now`), `set_catch` scopes to `current_user.catches`; `set_viewable_catch` raises
  `RecordNotFound`, answered as a redirect with "Record not found" (owner and non-owner alike
  for a missing id; the logbook journey shows a non-owner lands on `/spots`).
- Finding (not fixed here): "Delete catch" on `catches/edit.html.erb` and "Delete" on
  `spots/edit.html.erb` have no `turbo_confirm`, unlike Delete Account and bite reports, so one
  tap deletes a catch with its photo and trophies. Worth a separate product card.
- Invariants: spot privacy (the catch's spot is the angler's own; no coordinates asserted),
  feed seed/anchor (the follower reads `/feed?type=catches`, a fresh load; no paging), N+1
  (prosopite raises in request specs; the turbo-stream example should not need an allowance).

## Log
- 2026-12-21 refiner: created from I-092 (2)
- 2026-12-21 judge: approve (gate 1 round 1): 5 observable criteria with real Verifies (e2e/journeys.spec.ts, spec/requests/catches_spec.rb, spec/models/catch_spec.rb, spec/routing/ownership_sweep_spec.rb); web path a person uses, no dialog assertion either way, journey projects only; missing turbo_confirm left as a finding for a product card; flag none, no migration, hard_stop [] (deletes only its own seeded catch in the CI DB); invariants named (spot privacy, seed/anchor, prosopite). Judge set depends_on [S2F-129] to serialize journeys.spec.ts.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/387 (branch `card/S2F-130-catch-deletion-journey`, head a06accdd). This PR adds tests only. No `app/`, `lib/` or `config/` change.
- Quick checks (2026-12-21):
  - `bin/lint` passed.
  - `bin/tests-accompany-code --base origin/main` passed (no behaviour change).
  - `bin/app-map --check` passed.
  - `bin/verify --fast`: rubocop is clean. RSpec ran 2383 examples with 3 failures, all in `spec/redis/rack_attack_spec.rb`. Those counters live in the real Redis that parallel worktrees share. Run alone, the file passes 7/7. My diff touches nothing those specs load.
- CI gate: green on a06accdd (2026-12-21), with RSpec, Playwright e2e and every other check succeeding.
- Red first: every criterion already holds on current code, so each new test passed when written. To show each test can fail, I injected one fault at a time into the app, never committed it, and reverted it.
  - `bin/rspec spec/requests/catches_spec.rb -e 'turbo stream removes'` with the `turbo_stream.remove` line deleted from `catches/destroy.turbo_stream.erb`: `expected "<turbo-stream action=\"prepend\" target=\"flash\">...Catch was successfully deleted..." to include "<turbo-stream action=\"remove\" target=\"catch_1\">"`
  - `bin/e2e e2e/journeys.spec.ts -g "delete a catch" --project journeys-desktop`, same fault: `expect(locator).toHaveCount(expected) failed Expected: 0 Received: 1` at the `turbo-frame#catch_<id>` count after the delete.
  - `bin/rspec spec/models/catch_spec.rb -e 'destroys its trophies and likes'` with `dependent: :destroy` removed from `has_many :trophies`/`:likes`: `PG::ForeignKeyViolation ... Key (id)=(1) is still referenced from table "trophies"`
  - `bin/rspec spec/requests/catches_spec.rb -e "refuses to delete another angler's private catch"` with `set_catch` changed to `Catch.find`: `expected Catch.count not to have changed, but did change from 1 to 0`
  - `bin/rspec spec/requests/catches_spec.rb -e 'deleted catch redirects'` with the `record_not_found` alert text changed: `Failure/Error: expect(flash[:alert]).to eq('Record not found')`
- bin/e2e: the new journey passes on desktop and mobile. The logbook journey (`logCatch` was refactored) also passes on both, 4/4.
  - Local harness limit, not fixed here (out of scope: `bin/`): `bin/e2e` hard-codes `127.0.0.1:4010` for `azure_url`/`content_safety_url` and ignores `E2E_STUB_PORT`. With a non-default stub port, the logbook journey's moderation wait times out. I ran it with a temporary copy pointed at 4430 (not committed). CI uses the default ports and is unaffected.
- SPEC_CLOCK: utc-midnight, month-end, year-end and leap-day all pass (4/4 new examples each).
- Files changed:
  - `e2e/journeys.spec.ts`: the new journey, added after S2F-129's account deletion journey. The logbook journey's `logCatch` closure moved to a module-level `logCatchThroughForm`, with the same steps.
  - `spec/requests/catches_spec.rb`
  - `spec/models/catch_spec.rb`
- For the reviewer:
  - The design decision says "No photo", but `TrophyAwarder` only awards a catch that has a photo. Without one, criterion 1's Trophy Case step cannot pass. The journey attaches an ordinary photo (not the flagged height) and does not wait for moderation, because the trophy is awarded when the catch is saved.
  - Criterion 5: `ownership_sweep_spec.rb` covers only a public catch, so I added the private-catch refusal example.
  - Dialog: the journey registers `page.once('dialog', accept)` and asserts neither way (I-096).

## Review
History: round 1 approve (diff 42aab0e3..a06accdd, 0 findings; Review-only principles 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 ok, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 n/a, 12 ok). Round 2 (this one): catch-up identity check.

Diff identity: same (old base 42aab0e3, old head fa93bd72, new main 3cf160cb, new head 91e420b3)

Verdict: approve

- `bin/catch-up-check --old-base 42aab0e3 --old-head fa93bd72 --new-main 3cf160cb --new-head 91e420b3`: `Catch-up: clean`, exit 0. My own comparison of `git diff 42aab0e3 fa93bd72` with `git diff 3cf160cb 91e420b3`, ignoring `index` lines, is byte-identical: the same 3 files (`e2e/journeys.spec.ts`, `spec/models/catch_spec.rb`, `spec/requests/catches_spec.rb`), +150/-21. `docs/app_map.yml` is not touched.
- merge-base(3cf160cb, 91e420b3) = 3cf160cb, and `origin/card/S2F-130-catch-deletion-journey` = 91e420b3.
- `CI gate` on 91e420b3: completed/success.
- Since round 1 the old head has moved from a06accdd to fa93bd72 with QA's test-only commit (`e2e/journeys.spec.ts`, +12/-5). I read it. It closes my round-1 optional point: the crew's absence checks on `/feed?type=catches` and `/trophies` now first assert that the page rendered (the selected Catches tab and `#feed_items`, then the "Trophy Case" h1). It loosens nothing, and the round-1 verdict holds for it.

Findings: none.

Review-only principles: unchanged from round 1 (the diff is identical, plus the reviewed QA delta): 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 ok · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 n/a · 12 ok

## QA
History: round 1 on fa93bd72, 2026-12-21. Round 2 (re-score after catch-up) on 91e420b3, 2026-12-21: auto_merge/low, unchanged.

Tested in `/home/user/wt/S2F-130` on `card/S2F-130-catch-deletion-journey` (a06accdd, then my test-only commit fa93bd72). Flag none, ios false.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Public catch is seen by a follower in `/feed?type=catches` and `/trophies` | pass | Journey "logbook: delete a catch, ..." setup step (species card visible on the feed, 2 trophy cards); `/tmp/s2f130-tools/e2e e2e/journeys.spec.ts -g "delete a catch"`: desktop and mobile pass |
| 2 | Edit, then Delete catch: the card leaves the page without a reload, the flash shows, no "Content missing", still gone after a reload | pass | Same journey (window marker survives, `turbo-frame#catch_<id>` count 0, `expectFlash`, `expectNoBrokenFrame`, reload); `spec/requests/catches_spec.rb` "as a turbo stream removes the catch's card and shows the deleted flash" asserts the remove stream, the flash stream and its text |
| 3 | The follower no longer sees it; the old URL answers "Record not found" to both | pass | Journey crew and old-URL steps; `spec/requests/catches_spec.rb` "GET /catches/:id of a deleted catch redirects with Record not found" (owner's and another's) |
| 4 | Deleting a catch deletes its trophies and likes | pass | `spec/models/catch_spec.rb` "destroys its trophies and likes when it is destroyed" (Trophy -2, Like -1) |
| 5 | Another angler's DELETE deletes nothing, public or private | pass | `spec/routing/ownership_sweep_spec.rb` catches#destroy (public) + new "refuses to delete another angler's private catch". My own fault check: `set_catch` -> `Catch.find` makes it fail (`expected Catch.count not to have changed, but did change from 1 to 0`), reverted |

Reviewer's optional point, closed (tests only, commit fa93bd72, pushed): after the delete, the crew's `/feed?type=catches` and `/trophies` checks were absence-only and would pass on an error page. Each visit now first asserts the page rendered (feed: the selected tab of the "Filter feed by type" tablist reads Catches and `#feed_items` is attached; trophies: the h1 "Trophy Case" is visible), then that there is no `.m3-spot-card`/`.m3-trophy-card` for the species, then the raw-content check. Proven not vacuous: pointing the crew at `/feed?type=bogus` fails the tab anchor, and pointing it at `/trophies/0` fails the heading anchor (both local edits, reverted). The species name ("Runfish <digits>") survives `capitalize_name`/`titleize`, so the case-sensitive content check is not fooled by capitalization.

Other checks:
- `bin/rspec spec/requests/catches_spec.rb spec/models/catch_spec.rb spec/routing/ownership_sweep_spec.rb`: 147 examples, 0 failures.
- SPEC_CLOCK utc-midnight, month-end, year-end, leap-day: the 4 new examples pass under each.
- Unhappy paths: another angler's private catch (criterion 5); a non-owner and the owner on a deleted id (criterion 3). Signed out is covered by the existing request specs; no `:app` work (out of scope).
- Tests only: no `app/`, `lib/`, `config/` change, and no file in `config/mutation.yml` touched, so mutation testing is n/a.
- Ran: `bin/lint` (pass), `bin/test-hygiene` (clean), `bin/verify --fast` (passed), `bin/spec-for --no-system` over the card's files (2383 examples, 0 failures, 63 pending). Full `bin/verify` not run (CI gate is the full proof).
- Test-only commit pushed: the orchestrator should re-score risk on fa93bd72.

Verdict: pass

## Risk
History: round 1 (this one), 2026-12-21.

Verdict: auto_merge

- Head fa93bd72, merge-base origin/main 42aab0e3. Tier low, 6 structural points (size only; 3 files, 171 lines), no other factors.
- Changed-line coverage: 100% (0 of 0 executable app lines; tests only), tier needs 80%.
- Full suite excluding system specs (cloud session, no Chrome): 5533 examples, 0 failures, 63 pending; line coverage 97.81%. System specs and the e2e journey rely on `CI gate`.
- CI gate: completed/success on fa93bd72, no failed workflow.
- Round 2: head 91e420b3, new main 3cf160cb (clean catch-up). bin/risk-score: tier low, 6 structural points, changed-line coverage 100% (0/0), exit 0. CI gate green on 91e420b3 (per caller). Suite not re-run; the card diff is still tests only and the catch-up added no app change from this card.
- Hard stops: none. Gaps: none (no app, lib or config change; the e2e journey is destructive but runs only in journey projects against the CI e2e database).

## Conflicts

- 2026-12-21 catch-up to main 3cf160cb: merged with no conflicts. Main brought in `spec/routing/native_variant_sweep_spec.rb` and `spec/services/feed_sources_spec.rb` (S2F-126 #373 and S2F-132 #371), and the card's diff does not touch either file. Nothing was hand-merged.
- Quick check: card specs plus main's new specs gave 201 examples and 0 failures. `bin/verify --fast` passed with 2454 examples, 0 failures and 63 pending.
- Catch-up: clean (old base 42aab0e3, old head fa93bd72, new main 3cf160cb, new head 91e420b3; `bin/catch-up-check` exit 0)
- Verdict: resolved

## Release
- 2026-12-21 releaser: merged PR 387, merge commit 88bf2926b8b8dea2a57407c26581fe18eaa25f47 (squash, pinned to head 91e420b3). Previous release: v257 (3cf160cba13aae8fc0e4b2a8e35f85b76b95cd03). Waiting on release-watcher.
- 2026-12-21 release-watcher: Heroku v258 released 88bf2926 at 2026-12-21T10:17:59Z (previous v257, 3cf160cb). Gate run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50778789506 success. Sentry watch since 10:17:59Z: four 8-minute windows (to 10:26, 10:34, 10:43, 10:51), each healthy with 5 checks, no new issues; monitor.yml latest run green and before SINCE. No rollback.
Status: released
