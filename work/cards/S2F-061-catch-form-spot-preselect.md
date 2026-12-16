---
id: S2F-061
title: "Log a catch here" opens the catch form with your spot already chosen
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-018
branch: card/S2F-061-catch-form-spot-preselect
depends_on: [S2F-060]   # the spot_patterns registry entry (listing catches_controller.rb) and the panel's link
touches_schema: false
ios: false
flag: spot_patterns
hard_stop: []
overlaps: [S2F-060]     # same flag; app/controllers/catches_controller.rb is also where I-040/I-025 will read spot_id later
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 1, refine: 0 }
risk: auto_merge/low
pr: 316
---

## Why
S2F-060's empty state ("Log 3 catches here to see your patterns") links to
`/catches/new?spot_id=<id>`, but `CatchesController#new` ignores `spot_id` today (judge note,
work/decisions.md 2026-12-16 I-018), so the angler lands on the form and has to pick the spot
they were just looking at. This card makes the form honour that parameter for the angler's
own spots only.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. From the "What works here" empty state on an own spot, "Log a catch here" opens the catch form with that spot already selected in "Where did you catch it?"; saving the catch without touching the spot logs it at that spot, and the spot page then reads "You've logged 1 here".
   Verify: e2e: `e2e/journeys.spec.ts` "spot patterns: log a catch here preselects the spot" · integration: `spec/requests/catches_spec.rb` "new preselects an own spot from spot_id"
2. A `spot_id` that is not one of the viewer's own spots (another angler's public, shared or private spot, a missing id, or junk text) opens the same plain form with no spot selected, the same status (200) and no hint whether that id exists; the existing `catch_params` refusal of unowned spots on create is unchanged.
   Verify: integration: `spec/requests/catches_spec.rb` "new ignores a spot_id the viewer does not own (public, shared, private, missing, junk)" and the existing "logs the catch spot-less rather than at a spot the user does not own" example still green
3. With the `spot_patterns` flag off for the viewer, `/catches/new?spot_id=<own spot>` opens the form with no spot selected, exactly as before; `/catches/new` without the parameter is unchanged either way, and the page keeps `authenticate_user!` and `ensure_eula!`.
   Verify: integration: `spec/requests/catches_spec.rb` "new ignores spot_id when spot_patterns is off", "new without spot_id leaves the spot blank", the existing "redirects a guest to sign in" example, and a new "new sends a user without terms to the EULA page"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Only `CatchesController#new` changes: build the catch as today, then set `spot: current_user.spots.find_by(id: params[:spot_id])` when `params[:spot_id].present? && FeatureFlag.enabled?(:spot_patterns, current_user)`. `find_by` (not `find`), so an unowned or bad id falls back silently to no spot; never `Spot.find`.
- `catch_params`, `create`, the form partial, and the bite-mode files are untouched. The form already renders `@catch.spot_id` as the selected option of the `md_select`.
- No new route, no hidden "from" field, no `logged_via` value: counting catches from this link is the deferred admin card (S2F-060 open question 2).
- Do not edit `docs/feature_flags.yml`: S2F-060's `spot_patterns` entry already lists `app/controllers/catches_controller.rb`. Editing an existing entry would make this a `gate_integrity` stop.
- Judge: "same form as no id" is checked on what the angler can see (no option selected, same status, no error or flash, same options list), not on raw bytes: the CSRF token differs per request.
- `docs/app_map.yml`: add one line to the `catches` feature's notes ("new preselects an own spot from ?spot_id= behind spot_patterns").

## Out of scope
- Preselecting a bait, species or time from the spot (I-025, which waits for I-027's stale-bait fix).
- Using `spot_id` from any other page (spots list, I-040) or the Mark Spot flow.
- Native iOS work.

## Notes for the developer
- Files: `app/controllers/catches_controller.rb`, `spec/requests/catches_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml`.
- Invariants: spot privacy (own spots only, `current_user.spots`, same rule as `catch_params`; an unowned id must render byte-for-byte the same form as no id, so ids can't be probed); `ensure_eula!` stays on; N+1 not affected (one `find_by`).
- The journey can extend S2F-060's: on the empty state click "Log a catch here", assert the select's chosen option is the spot name, pick a species, save, go back to the spot page.
- In test an unset flag counts as on; stub `FeatureFlag.enabled?` for the off case.

## Log
- 2026-12-16 refiner: created
- 2026-12-16 judge: approve (after S2F-060; flag held at admins until the I-018 metric card ships)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/316 (branch card/S2F-061-catch-form-spot-preselect, head a194f57)
- Quick checks (2026-12-16): `bin/verify --fast` pass, `bin/lint` pass, `bin/tests-accompany-code --base origin/main` pass, `bin/changed-lines-coverage --only ruby` 2/2 lines, 2/2 arms. `spec/requests/catches_spec.rb` green under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day.
- CI gate: green on a194f57 (2026-12-16T08:45Z); Playwright e2e (which runs the new journey), RSpec both legs and the changed-lines gate all green.
- Red first (commit bc40a61, tests only):
  - `bin/rspec spec/requests/catches_spec.rb` -> "new preselects an own spot from spot_id": `expected: ["14"] got: [""]`
  - The other new examples (unowned/missing/junk, flag off, no spot_id, EULA) are guards on behaviour that already held; they passed before the code and still pass, as the card intends ("unchanged").
  - e2e journey "spot patterns: log a catch here preselects the spot": not runnable in this cloud session (no Playwright); would fail on `md-select-option[selected]` count before the code. CI's Playwright job is the proof.
- bin/e2e: not run locally (cloud session); ESLint and tsc over e2e pass.
- Files: `app/controllers/catches_controller.rb`, `spec/requests/catches_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml` (catches notes).
- For the reviewer:
  - `find_by(id: "19abc")` resolves to spot 19 through Rails' integer cast (the same cast `catch_params`' `exists?` uses). That only ever finds one of the viewer's OWN spots, so nothing is probed; I kept `find_by` exactly as the design decision says and used `'junk'`, `'-1'` and `''` as the junk cases.
  - "Same form" is compared on what the angler sees: status, the select's option list, the selected option and any flash/alert text, not raw bytes.

## Review
History: round 1 approve on a194f57 (below); round 2 (catch-up re-review) approve on bd81090.

### Round 2 (2026-12-16, catch-up merge)
Verdict: approve
Diff identity: same. `git diff 1d2cec3f99ec5e228f605089783d33ab4bac12be 0d3ad74b6084e4e6faebdaec72b12b92ea146b5d` equals `git diff 6453105e7669cc1b0b6fc2caac852567d917773d bd810908a32f172d03970949c9bd5903f2328329` once index lines are dropped (4 files: catches_controller.rb, docs/app_map.yml, e2e/journeys.spec.ts, spec/requests/catches_spec.rb).
- Merge: bd81090 has parents 0d3ad74 + 6453105. Main brought only PR 312. The two app_map.yml hunks are in different features, and the card's catches note comes through unchanged.
- QA commit 0d3ad74 is test-only: 89 lines added to spec/requests/catches_spec.rb, and no existing example is deleted, skipped or loosened. It covers trailing-text, out-of-range, array and hash ids, a blocker's spot, a co-owned spot, the app variant, the admins flag stage on real ENV, the round trip to create and a guest redirect. The QA examples assert on the selected option or the whole select's HTML, and the round trip is checked by `Catch.last.spot`. No stub replaces the controller.
- CI gate on bd81090: completed/success at 2026-12-16T10:30:35Z (check-runs API). Every applicable workflow passed, including both RSpec legs, Playwright e2e and Tests accompany code. The 5 "Already passed on its pull request?" checks were skipped, and those are not gate legs.
Findings: none.
Review-only principles: unchanged from round 1 (the diff is identical). 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 n/a · 12 ok

### Round 1
Verdict: approve
Range: base 1d2cec3f99ec5e228f605089783d33ab4bac12be (origin/main, merge-base) .. head a194f5723ecbbb5d67b95b62f5ed7227de27902e. CI gate: completed/success on a194f57 (check-runs API, 2026-12-16T08:45:53Z).

Findings: none.

Checked:
- AC1: `CatchesController#new` (app/controllers/catches_controller.rb:24-28) sets `@catch.spot` from `current_user.spots.find_by(id:)` behind the flag, as the design decision says. The request spec "new preselects an own spot from spot_id" was red first (bc40a61, `expected ["14"] got [""]`). The e2e journey "spot patterns: log a catch here preselects the spot" clicks the S2F-060 link, asserts the selected option and the JS value with a second own spot present, saves without touching the spot, and reads "You've logged 1 here". It runs in CI Playwright, which is green.
- AC2: `User#spots` goes through `user_spots`, so a shared spot (via `spot_shares`) is not matched. The spec compares status, the option list, the selected option and the flash text for public, shared, private, missing, 'junk', '-1' and '' against the plain form. `catch_params` and `create` are untouched.
- AC3: the flag-off spec stubs only `(:spot_patterns, anything)` and calls through otherwise. The no-param and EULA specs are present, and `authenticate_user!`/`ensure_eula!` are not skipped. These are guards on behaviour that already held, which the card asks for ("unchanged").
- Scope: only the four files the card names. There is no new route, so `route_coverage.yml` needs nothing. `docs/feature_flags.yml` is untouched and already lists catches_controller.rb. No form, `catch_params` or bite-mode change. app_map catches notes are updated.
- No `.github/`, `script/ci/` or `bin/ci-*` changes. No migration. N+1: one `find_by`.

Optional:
- `find_by(id: "<own id>abc")` casts to the integer and preselects that own spot. The red-commit spec listed `"#{spot.id}abc"` as junk, and the green commit swapped it for `'-1'`. Strictly, AC2's "junk text" shows the plain form only for non-numeric-prefixed text. This is not a privacy issue, because only the viewer's own spots can match, and the design decision mandates `find_by`. The dev disclosed it in ## Dev. If the judge wants strict behaviour, a follow-up could require `params[:spot_id].to_s.match?(/\A\d+\z/)`.

Review-only principles: 1 ok (no coordinates or location text added, own spots only) · 2 n/a (signed-in page) · 3 n/a (no disabled checks) · 4 n/a (no AzureService) · 5 n/a (no turbo-frame form failure path changed) · 6 n/a (no feed code) · 7 n/a (no admin aggregation) · 8 n/a (no backfill/migration) · 9 ok (preselect spec red first; guards are card-requested; the flag stub doesn't replace the controller under test) · 10 n/a (no new way to see or act on others' content; only own spots) · 11 n/a (no new UI; existing select) · 12 ok (commit messages, PR, comments and specs carry no personal details)

## QA
History: round 1 (this one), 2026-12-16, head a194f57 -> 0d3ad74 (test-only commit pushed; re-score risk on the new head).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | "Log a catch here" opens form with own spot preselected; save logs it there; spot page reads "You've logged 1 here" | pass | `spec/requests/catches_spec.rb` "new preselects an own spot from spot_id" (fails with controller reverted to main); e2e `e2e/journeys.spec.ts` "spot patterns: log a catch here preselects the spot" green in CI Playwright e2e on a194f57 (no Chrome here). QA added: "saving the preselected form unchanged logs the catch at that spot", "preselects a spot the viewer co-owns with another angler", "preselects in the Hotwire Native app variant too" (all fail with controller reverted) |
| 2 | Unowned/missing/junk spot_id gives the same plain form, 200, no hint; `catch_params` refusal unchanged | pass | "new ignores a spot_id the viewer does not own (public, shared, private, missing, junk)" and "logs the catch spot-less rather than at a spot the user does not own" green; QA added "shows the plain form for a stranger id with trailing text, an out-of-range id and array/hash params" (`<stranger id>abc`, `<id>.0x`, 99999999999999999999999, `spot_id[]=`, `spot_id[x]=`, `%20`) and "shows the plain form for a spot of an angler who blocked the viewer". Mutant `current_user.spots` -> `Spot` is killed by 3 examples. Note: `<own id>abc` still preselects that OWN spot (integer cast, find_by as the design decision mandates); it reveals nothing about other spots, as Review said |
| 3 | Flag off -> no preselect; no-param unchanged; `authenticate_user!` + `ensure_eula!` kept | pass | "new ignores spot_id when spot_patterns is off", "new without spot_id leaves the spot blank", "new sends a user without terms to the EULA page"; QA added "new with spot_id still redirects a guest to sign in" (the existing guest example only hits /catches) and "follows the flag stage: admins-only preselects for an admin and not for a member" (real ENV stage, no method stub) |

- Clock: `spec/requests/catches_spec.rb` 35/35 green under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day.
- Proof tests mean something: with `app/controllers/catches_controller.rb` reverted to origin/main, 5 examples fail (dev's preselect + 4 QA preselect examples); with the scope mutated to `Spot.find_by`, 3 fail. The catches controller is not in `config/mutation.yml`.
- CI on a194f57: CI gate, Playwright e2e, RSpec (both legs), Tests accompany code all success. CI gate on 0d3ad74 was in progress at hand-off.
- Not run here: UI in a browser (no Chrome/Playwright in this session; CI Playwright is the proof), the full `bin/verify`.
- Ran: `bin/verify --fast` pass; `bin/spec-for --no-system app/controllers/catches_controller.rb spec/requests/catches_spec.rb` 169 examples, 0 failures; rubocop and test-hygiene clean on the spec.

Verdict: pass

## Risk
History: round 1 auto_merge/low on 0d3ad74 (2/2 lines, 4774 examples); round 2 (this one), head bd81090.

Verdict: auto_merge
- Tier: low. Structural points: 6 (size: 4 files, 210 lines; no hard-stop categories, no schema, no flag-file edit).
- Changed-line coverage: 100.0% (2/2 lines) vs 80% needed for the tier.
- Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 4775 examples, 0 failures, 63 pending. System specs rely on CI gate.
- CI gate on bd81090: completed/success (all workflows incl. Playwright e2e, RSpec both legs, Tests accompany code green).
- Hard stops: none.
- Gaps: none (0). Sanity check: only `current_user.spots.find_by` is added; no coordinates or other users' data rendered; `<own id>abc` preselecting an own spot is not a leak (Review noted it).

## Privacy
Round 2, head bd81090 vs 6453105: 0 findings; the catch-up merge added nothing, same 4 files.

Round 1: privacy-auditor, 2026-12-16, head 0d3ad74 vs 1d2cec3: 0 findings (0 HIGH / 0 MEDIUM / 0 LOW). CatchesController#new looks up current_user.spots.find_by(id: params[:spot_id]); unowned, missing and junk ids give the plain form with no difference in output (no probing oracle); no coordinates rendered; catch_params unchanged; auth and EULA guards inherited.


## Conflicts
- 2026-12-16: merged origin/main (6453105, PR 312) into card/S2F-061-catch-form-spot-preselect. No textual conflicts; `git merge` auto-merged everything.
- Changed on both sides: `docs/app_map.yml` only. Main (PR 312) changed the welcome-back/dismissible entries; this card added the `?spot_id=` preselect note to the catches notes. The hunks are in different features and were auto-merged with both kept; `bin/app-map --check` OK.
- Quick checks: `bin/rspec spec/requests/catches_spec.rb` 35 examples, 0 failures; `bin/verify --fast` pass. The e2e journey is left for CI Playwright.
- Verdict: resolved
- Catch-up: not clean (`docs/app_map.yml` is in both main's diff since the old base and the card's diff; the merge had no conflicts and `git diff <old base> <old head>` equals `git diff <new main> <new head>` apart from index lines). Old base 1d2cec3f99ec5e228f605089783d33ab4bac12be, old head 0d3ad74b6084e4e6faebdaec72b12b92ea146b5d, new main 6453105e7669cc1b0b6fc2caac852567d917773d, new head bd810908a32f172d03970949c9bd5903f2328329 (pushed).

## QA (round 2, catch-up re-check)
History: round 1 pass on a194f57 -> 0d3ad74; round 2 (this one), 2026-12-16, head bd810908a32f172d03970949c9bd5903f2328329 (merge of origin/main 6453105, PR 312).

- Card diff unchanged: `git diff 0d3ad74 bd81090` touches only PR 312's welcome-back/dismissible files and `docs/app_map.yml`; `catches_controller.rb`, `spec/requests/catches_spec.rb`, `e2e/journeys.spec.ts` untouched. No new tests pushed.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Own spot preselected; save logs it there | pass | `spec/requests/catches_spec.rb` preselect examples green; e2e journey left to CI Playwright |
| 2 | Unowned/missing/junk -> plain form; `catch_params` unchanged | pass | same spec, unowned/junk/blocked examples green |
| 3 | Flag off / no param / auth + EULA unchanged | pass | same spec, flag-off, no-param, guest, EULA examples green |

- Clock: `spec/requests/catches_spec.rb` 35/35 under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day.
- Ran: `bin/verify --fast` pass; `bin/spec-for --no-system app/controllers/catches_controller.rb spec/requests/catches_spec.rb` 169 examples, 0 failures.
- CI gate on bd81090: in progress at hand-off (system specs and Playwright rely on it).

Verdict: pass

## Release
- 2026-12-16 releaser: squash-merged PR 316 as cba8cdd1bb64c3c07e07c010ac72a6ba5a23e69f (head bd81090). Previous release (rollback target): Heroku v190, 6453105e7669cc1b0b6fc2caac852567d917773d. Hard-stop re-check on bd81090: none. CI gate success. Awaiting release-watcher.
- 2026-12-16 release-watcher: released as Heroku v191 (cba8cdd, live 10:48:51Z, previous v190 = flag-rollout config change for spot_patterns). Gate run 49778992265 (Post-deploy gate cba8cdd1): success. Sentry watch 30 min, 16 checks: healthy. monitor.yml latest run success (05:13Z, before release). No rollback, no flag-off. Live release still v191 at 11:20Z. Status: released.
