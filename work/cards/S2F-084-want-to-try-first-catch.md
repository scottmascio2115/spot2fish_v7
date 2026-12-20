---
id: S2F-084
title: Logging the first catch at a want-to-try spot takes it off the list and says so
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-051
branch: card/S2F-084-want-to-try-first-catch
depends_on: [S2F-083]   # the spots.want_to_try column, WantToTry module and the flag's registry entry (which already lists catches_controller.rb and bite_mode_controller.rb)
touches_schema: false
ios: false
flag: want_to_try_spots
hard_stop: []
overlaps: [S2F-083, S2F-085]   # same flag and app/services/want_to_try.rb; app/controllers/catches_controller.rb and bite_mode_controller.rb are also hot for I-053's bite-report cards (reserved S2F-089..S2F-092)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 354
---

## Why
I-051: "When the owner logs a catch at the spot, the mark clears and the catch create Turbo
Stream says 'First catch at a spot from your list'." A want-to-try spot that has been fished is
no longer a place to try; leaving it marked would keep a proven spot in the scouting list. The
first catch at a listed spot is also a small moment worth marking. S2F-083 adds the mark; this
card clears it.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. With `want_to_try_spots` on, an angler logs a catch on the catch form at one of their own spots marked "Want to try": the catch saves as before, the confirmation reads "Catch was successfully logged. First catch at a spot from your list!", and the spot no longer shows the "Want to try" chip or appears under the My Spots "Want to try" filter. This holds on the web (Turbo Stream), a plain HTML post (redirect notice) and the app variant (redirect notice).
   Verify: e2e: `e2e/journeys.spec.ts` "want to try: the first catch at a listed spot clears it" · integration: `spec/requests/want_to_try_catch_spec.rb` "catch at a marked own spot clears it and says so (turbo stream)", "same over html and the app variant"
2. A catch at an unmarked spot, with no spot, or a catch that fails validation shows the usual "Catch was successfully logged." (or the form errors) and changes no spot. A second catch at the same spot after it was cleared says nothing extra.
   Verify: integration: `spec/requests/want_to_try_catch_spec.rb` "catch at an unmarked spot says nothing extra", "spot-less catch changes no spot", "failed save leaves the mark", "second catch says nothing extra"
3. A `catch[spot_id]` naming another angler's marked spot never clears it (the catch is saved spot-less by the existing `catch_params` rule), and a co-owner's catch at a shared-ownership marked spot does clear it.
   Verify: integration: `spec/requests/want_to_try_catch_spec.rb` "another angler's marked spot is never cleared", "a co-owner's catch clears the mark" · unit: `spec/services/want_to_try_spec.rb` "clear_for_catch! clears only an own marked spot and returns whether it did"
4. In bite mode at a marked own spot, the first logged fish clears the mark and the bite page's last-action line reads "Logged <species>. First catch at a spot from your list!"; Undo removes the catch but does not re-mark the spot.
   Verify: integration: `spec/requests/bite_mode_spec.rb` "the first bite-mode catch at a marked spot clears it and says so", "undo does not re-mark the spot"
5. With the flag off for the angler, logging a catch (form or bite mode) at a marked spot leaves the mark in place and shows only the usual message. Editing a catch onto a marked spot, or pinning catches to it from the spot form, never clears it.
   Verify: integration: `spec/requests/want_to_try_catch_spec.rb` "flag off: the mark stays and no extra message", "catch update onto a marked spot leaves it", "pinning catches from the spot form leaves it" · `spec/requests/bite_mode_spec.rb` "flag off: bite mode leaves the mark"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- One rule, in `app/services/want_to_try.rb`: `WantToTry.clear_for_catch!(catch)` returns false unless `catch.spot_id` is present and `enabled?(catch.user)`; otherwise it runs one conditional update, `Spot.where(id: catch.user.spots.where(id: catch.spot_id).select(:id), want_to_try: true).update_all(want_to_try: false)`, and returns whether a row changed (`== 1`). The ownership subquery is defence in depth on top of `catch_params`. The conditional WHERE makes two simultaneous catches report "first" only once. No `updated_at` bump: the mark is owner-only state, not content, so sitemap lastmod and any recency ordering must not move.
- `CatchesController#create`: after `@catch.save` succeeds, `first = WantToTry.clear_for_catch!(@catch)`; the notice passed to `refresh_or_respond_with_success` is `'Catch was successfully logged. First catch at a spot from your list!'` when `first`, else unchanged. `catches/create.turbo_stream.erb` is unchanged (it already renders the flash). `update`, `new`, `catch_params` and the S2F-061/S2F-062 code are untouched.
- `BiteModeController#create`: after `create!`, if `WantToTry.clear_for_catch!(new_catch)` the notice becomes `"Logged #{fish.name}. First catch at a spot from your list!"`. `undo` is untouched (it never re-marks). No change to `BiteModeSession`.
- `SpotsController#sync_catches` (pinning existing catches from the spot form) does not clear the mark: the angler is editing the spot and can untick the box in the same form.
- No flag registry edit: S2F-083's entry already lists both controllers, and the flag is read only inside `WantToTry`.
- `docs/app_map.yml`: add `spec/requests/want_to_try_catch_spec.rb` to `spots`; one line in the `catches` notes ("create and bite-mode create clear an own spot's want_to_try via WantToTry.clear_for_catch!; update never does").

## Out of scope
- Re-marking on undo or on catch delete.
- A push notification, feed item or email for the first catch.
- The /admin count (S2F-085), "Plan a trip from your list" (I-051 Slice 2, DEFERRED).

## Notes for the developer
- Files: `app/services/want_to_try.rb`, `app/controllers/catches_controller.rb`, `app/controllers/bite_mode_controller.rb`, `spec/services/want_to_try_spec.rb`, `spec/requests/want_to_try_catch_spec.rb` (new), `spec/requests/bite_mode_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml`.
- Invariants: spot privacy (own spots only, `current_user.spots`, the same rule as `catch_params`; the message never names another angler's spot); `ensure_eula!` unchanged; N+1: one UPDATE per create, no loop. Prosopite stays quiet.
- The journey can extend S2F-083's: after marking the spot, open the catch form, pick that spot and a species, save, see the "First catch at a spot from your list!" message, go to My Spots and see the chip gone and the "Want to try" filter empty.
- In test an unset flag counts as on; stub `FeatureFlag.enabled?` for the off cases.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/354 (branch `card/S2F-084-want-to-try-first-catch`, head `0bf8da1`). It is based on S2F-083's head `9607511` (PR 352), so it shows 083's commits until 352 merges. This card's own commits are `f2262d3` (failing tests), `f9c2efd` (code), `71761a2` (test tidy) and `0bf8da1` (bite-mode e2e journey, review round 1). I did not merge main.
- Quick checks passed 2026-12-19: `bin/verify --fast`, `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code --base origin/main` (ok), `bin/changed-lines-coverage --only ruby --base 9607511` (9/9 lines, 7/7 arms). After round 1, I re-ran `bin/lint` (ESLint, tsc over e2e and migration guard all clean) and `bin/tests-accompany-code` (ok). Round 1 changed only `e2e/journeys.spec.ts`.
- CI gate on `0bf8da1`: **green** (success, 2026-12-19). I did not re-run the earlier red run.
- SPEC_CLOCK: `utc-midnight`, `month-end`, `year-end` and `leap-day` each gave 71 examples, 0 failures over want_to_try_spec, want_to_try_catch_spec and bite_mode_spec.
- bin/e2e (2026-12-19): `bin/e2e e2e/journeys.spec.ts -g "want to try"` gave 6 passed (S2F-083's journey and this card's two, each on desktop and mobile).

Red first (before any app code, commit `f2262d3`):
- `bin/rspec spec/services/want_to_try_spec.rb`: the 4 clear_for_catch! examples raised `NoMethodError` (undefined method `clear_for_catch!` for module WantToTry).
- `bin/rspec spec/requests/want_to_try_catch_spec.rb`, "catch at a marked own spot clears it and says so (turbo stream)": `expected "Catch was successfully logged." to include "Catch was successfully logged. First catch at a spot from your list!"`
- same file, "same over html and the app variant", "a co-owner's catch clears the mark" and "second catch says nothing extra": `expected: "... First catch at a spot from your list!" got: "Catch was successfully logged."`
- `bin/rspec spec/requests/bite_mode_spec.rb`, "the first bite-mode catch at a marked spot clears it and says so" and "undo does not re-mark the spot": `expect(spot.reload.want_to_try).to be(false)` got `true`.
- `bin/e2e e2e/journeys.spec.ts -g "first catch at a listed spot"`: `expected flash Catch was successfully logged. First catch at a spot from your list! is not on the page` (desktop and mobile).
- Round 1, `0bf8da1`: the code already existed, so I showed the new journey red by temporarily deleting the `notice = ... if WantToTry.clear_for_catch!(new_catch)` line in `BiteModeController#create` (I did not commit that change). `bin/e2e e2e/journeys.spec.ts -g "first bite-mode fish"` gave 2 failed (desktop and mobile) at `e2e/journeys.spec.ts:616`: `Expected: "Logged Largemouth Bass. First catch at a spot from your list!" Received: "Logged Largemouth Bass."` With the line restored, both pass.
- These guard examples passed before the code and still pass, as they should, because they describe behaviour that does not change: "catch at an unmarked spot says nothing extra", "spot-less catch changes no spot", "failed save leaves the mark", "another angler's marked spot is never cleared", "flag off: ...", "catch update onto a marked spot leaves it", "pinning catches from the spot form leaves it", and "flag off: bite mode leaves the mark".

Review round 1 findings:
1. I added `e2e/journeys.spec.ts` "want to try: the first bite-mode fish at a listed spot clears it". It marks an own spot through the edit form, then opens bite mode from the spot page and taps Largemouth Bass. It checks that `.m3-bite-mode__last-action` reads "Logged Largemouth Bass. First catch at a spot from your list!". It then logs a second fish of a different species through "Other", so the 3-second double-tap rule does not apply and no sleep is needed, and checks that the line reads only "Logged <species>.". Finally it presses Undo twice, until the tally shows no fish, and checks that `/spots?filter=want_to_try` is empty (no cards, plus the empty-state text). The red evidence is above. There is no test.skip.
2. The fresh run on `0bf8da1` is green, and I re-ran nothing. I did not add the desktop occurrence to I-078's Evidence: this task did not ask me to edit `work/ideas.md`, so the orchestrator should add run/job 155720748907 on head `71761a2` (journeys-desktop, `e2e/journeys.spec.ts:585`).

Files changed: `app/services/want_to_try.rb`, `app/controllers/catches_controller.rb`, `app/controllers/bite_mode_controller.rb`, `spec/services/want_to_try_spec.rb`, `spec/requests/want_to_try_catch_spec.rb` (new), `spec/requests/bite_mode_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml` (new spec under `spots`, the `spots` summary and the `catches` notes).

For the reviewer:
- `clear_for_catch!` carries an inline `rubocop:disable Naming/PredicateMethod`, with its reason on the same line. The card fixes the name, and the method returns a boolean.
- `CatchesController` would have gone over `Metrics/ClassLength` (100) with a helper method, so the notice is built inline in `create` (`notice += ...`). The class is now at the limit.
- The backdoor cannot set `want_to_try`, so both e2e journeys mark the spot through the edit form. I left `e2e/support/backdoor` alone.
- One unit example checks that a spot-less catch runs no SQL and a marked catch runs exactly one UPDATE and no SELECT, which keeps it to one statement per create.

## Review
History: round 1 (`9607511..71761a2`): changes, 2 findings (no bite-mode e2e for criterion 4; CI gate red from the I-078 trips flake). Round 2 (this one).

Range reviewed: `git diff 71761a2 0bf8da1`. Head `0bf8da121e27101749112790f37d492d0e5ac3c7`. The only commit since round 1 is `0bf8da1`, and it changes only `e2e/journeys.spec.ts` (+50 lines). No app code, spec, map or config changed, so the round-1 verification of the code still stands.

Verdict: approve

Round-1 findings:
1. Resolved. `e2e/journeys.spec.ts:588` "want to try: the first bite-mode fish at a listed spot clears it" marks an own private spot through the edit form, checks that it shows under `/spots?filter=want_to_try`, then opens bite mode from the spot page (`/catches/bite?spot_id=`) and taps Largemouth Bass. It asserts that `.m3-bite-mode__last-action` has exactly the text "Logged Largemouth Bass. First catch at a spot from your list!". A second fish, the run's own "Runfish" species logged through "Other", reads exactly "Logged <species>.". After two Undos the tally is empty and `/spots?filter=want_to_try` has 0 cards and shows the empty-state text. It uses exact `toHaveText`, so dropping the notice would fail it. The code existed before this test (review round), and `## Dev` records red evidence: with the `clear_for_catch!` notice line removed, the test failed on desktop and mobile with `Received: "Logged Largemouth Bass."`. The test has no skip and no sleep.
2. Resolved. `CI gate` on `0bf8da1` is `success`. Every check that applies succeeded, including Playwright e2e job 155724477969, 197 passed. The new journey passed on journeys-desktop (8.0s) and journeys-mobile (11.2s). The desktop occurrence was added to I-078's Evidence in `work/ideas.md`.

Optional:
- `spec/requests/want_to_try_catch_spec.rb:121` (from round 1) is a guard only. The unit spec pins the ownership subquery.

Review-only principles: 1 ok (the test seeds fixed test coordinates through the backdoor; no app change) · 2 n/a · 3 ok (unchanged from round 1; no new disables) · 4 n/a · 5 ok · 6 n/a · 7 n/a · 8 n/a · 9 ok (the new journey failed with the notice removed; it has no stubs) · 10 n/a · 11 ok (the bite-mode message now has e2e on journeys-desktop and journeys-mobile) · 12 ok

## Conflicts
- 2026-12-19 (orchestrator record): merged main f891d62 (S2F-083 squash, tree == 9607511) -> head 6927fb0. 4 add/add/content conflicts (S2F-083 on both sides) resolved with 3-way merge base 9607511; diff vs main identical to 9607511..0bf8da1. 71/0, verify --fast, lint pass. Catch-up: not clean (merge conflicts only).

## QA
History: round 1 (2026-12-19, head `6927fb0` -> `dfb7d1d`): pass.

Head tested: `6927fb0`; QA pushed the test-only commit `dfb7d1d` (8 examples in `spec/requests/want_to_try_catch_spec.rb`, `describe 'QA: who never clears a mark'`). CI gate on `dfb7d1d`: success (RSpec incl. changed-lines coverage, Tests accompany code, Changed JS lines: success). No mutation subject touched.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | First catch at an own marked spot clears it and says so (turbo stream, plain HTML, `:app`) | pass | `want_to_try_catch_spec` "catch at a marked own spot clears it and says so (turbo stream)", "same over html and the app variant"; QA "a catch clears only the spot it names, never the angler's other marked spots"; e2e "want to try: the first catch at a listed spot clears it" (desktop + mobile, `bin/e2e`). Running app on :3084 as qa-angler, desktop 1280 and phone 390: the flash reads "Catch was successfully logged. First catch at a spot from your list!", the card loses its chip, the filter is empty (`/tmp/qa084shots/{desktop,phone}-{1-filter-before,2-catch-flash,3-filter-after}.png`) |
| 2 | Unmarked / spot-less / failed / second catch: usual message, no spot changed | pass | dev examples "catch at an unmarked spot...", "spot-less...", "failed save...", "second catch..."; QA "a spot_id that does not exist is saved spot-less and touches no mark"; running app: the second catch at the cleared spot shows only "Catch was successfully logged." (both widths) |
| 3 | Another angler's spot never cleared; co-owner clears | pass | dev examples + unit `clear_for_catch!`; QA "a friend the spot is shared with (not an owner) never clears it, on the form or in bite mode" (SpotShare recipient: catch saved spot-less, bite mode 404, mark stays) |
| 4 | Bite mode: the first fish clears and says so; Undo does not re-mark | pass | `bite_mode_spec` examples; e2e "the first bite-mode fish at a listed spot clears it" (desktop + mobile); QA "bite mode over plain html and the app variant also clears the mark"; running app: the line reads "Logged Largemouth Bass. / Logged Bluegill. First catch at a spot from your list!", the filter stays empty after Undo (`/tmp/qa084shots/*-4-bite-first.png`, `*-5-filter-after-bite-undo.png`) |
| 5 | Flag off leaves the mark; catch edit and spot-form pinning leave it | pass | dev "flag off..." (form + bite), "catch update...", "pinning..."; QA "flag at admins: a member keeps the mark, an admin owner clears it" (the only example that kills the mutant `enabled?(nil)`: the stubbed flag-off examples match `anything`) |

Unhappy paths (QA examples): suspended poster refused with the mark kept; signed out and terms not agreed with the mark kept; deleting the clearing catch does not re-mark.
Proven to fail with `catches_controller.rb` + `bite_mode_controller.rb` reverted to main: "clears only the spot it names", "flag at admins", "deleting the clearing catch", "bite mode over plain html and the app variant". The other 4 are guards that passed before and after. Manual mutants of `want_to_try.rb` (drop the spot-id filter, `== 1` -> `>= 0`, flag read without the user): all killed.
SPEC_CLOCK utc-midnight / month-end / year-end / leap-day: 79/0 each (service, catch and bite-mode specs). `bin/test-hygiene` clean.
Ran: `bin/verify --fast` (pass); `bin/spec-for --no-system` (2775 examples, 0 failures); `bin/e2e e2e/journeys.spec.ts -g "want to try"` (6 passed). Full `bin/verify` not run (CI gate is the full run).
Observation, not this card: bite mode over plain HTML or the app variant redirects without a notice (S2F-042 design), so the "First catch" line shows only on the web turbo stream; the card asks only for the bite page's line. The want-to-try empty-state "New Spot" button (S2F-083) looks off: a large faded icon inside a tonal pill.

Verdict: pass

## Risk
Verdict: auto_merge
Tier: low. Structural points: 12 (size only; 8 files, 508 lines). No hard stops, no migration.
Changed-line coverage: 100.0% (9/9), the tier needs 80%.
Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 5414 examples, 0 failures, 63 pending. System specs are covered by `CI gate`.
CI gate on dfb7d1d: completed, success.
Sanity check: the change only touches owner-scoped `WantToTry.clear_for_catch!` (own spots via `current_user.spots`); no coordinates rendered, no public page added, flag-gated. No raise.
Gaps: none.
History: round 1 (this one).

## Release
- 2026-12-19: merged PR 354 as 09c5b88e3c6b7bf46eeb55a70bab37e63ae35e01 (pinned to dfb7d1d). Previous release v233, commit f891d62e8987a025a05e649195e76b6cdca21df3. Awaiting release-watcher.
- Release v234 (new), previous v233 (f891d62), live 2026-12-19T10:29:57Z, merge sha 09c5b88e3c6b7bf46eeb55a70bab37e63ae35e01.
- Post-deploy gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50476495516 success.
- Sentry watch: healthy in 4 windows (8, 8, 8, 6 min) covering 10:29:57Z to 11:01:10Z; no new issues, no uptime issue. monitor.yml latest run (2026-12-18) predates release.
- Undone: nothing. Fix idea: none.
- Status: released
