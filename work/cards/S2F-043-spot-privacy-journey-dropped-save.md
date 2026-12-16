---
id: S2F-043
title: When Save in the spot-privacy journey submits nothing, the journey fails at the click and says why (cause still open)
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-031             # the work/ideas.md entry this came from
branch: card/S2F-043-spot-privacy-journey-dropped-save
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-041, S2F-042]  # judge 2026-12-16: both edit e2e/journeys.spec.ts (bite journey ~1001, far from the spots journey ~202-410)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, spot-privacy, frontend]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 1, refine: 2 }
risk: auto_merge/low
pr: 307
---

## Why
`e2e/journeys.spec.ts` "spots: private stays private, public is fuzzed for everyone else, delete" [journeys-desktop] is the only browser-level proof of spot privacy. It failed 4 times in CI between 2026-12-12 and 2026-12-14 on PRs that did not touch spots (idea I-031: CI runs 49003652515, 49058193450, 49075063696, and Flake detection run 49332199945). The `e2e` job runs with no retries, so each failure turned the CI gate red. The last failure, at journeys.spec.ts:279, was `expected flash Spot was successfully updated. is not on the page ... path /spots/9/edit; #flash: none; form errors: none`. From that message alone nobody can tell whether the Save click sent nothing or the request got no answer.

The first version of this card bet on one cause: Save clicked while the `md-select` menu is still closing gets lost. The developer measured it on PR 307 and disproved it (`## Dev`: 30 throttled click-timing probes, including clicks during the close animation, all submitted; journey and probe 40/40 before and after). The CI trace and server log for the failing run cannot be read. The judge (mode blocked, 2026-12-16) re-cut this card to what PR 307 does prove. The journey's Save now goes through `submitForm`. That helper fails at the click, and says so, when no submission starts, so the next CI failure will show where the problem is. The root cause stays open. This card claims no fix.

## Acceptance criteria
1. The spots journey still passes, with its Save going through `submitForm`. The owner picks "Public — everyone", clicks Save once and sees "Spot was successfully updated.", and the spot is then public and fuzzed for everyone else.
   Verify: e2e: `e2e/journeys.spec.ts` "spots: private stays private, public is fuzzed for everyone else, delete" [journeys-desktop and journeys-mobile], `bin/e2e e2e/journeys.spec.ts -g "spots: private stays private" --repeat-each 20 --retries=0`: 20 of 20 on each project (recorded in `## Dev` and the PR), and green in the CI `e2e` job on the PR head.
2. If a click on a Turbo form's submit control starts no submission, the journey fails at that click. The message says so: "the Save click did not submit the form", whether the `submit` event fired, the invalid field names (names only, never values), and the `expectFlash` page summary (path, `#flash`, form errors). It does not wait for a flash that never comes, and it clicks exactly once.
   Verify: e2e: `e2e/journeys.spec.ts` "submitting helper names a click that did not submit the form" (form submission cancelled; asserts the message text and `saveClicks === 1`), green on both journeys projects. It was red first when `submitForm` only clicked (commit be9fea6, recorded in `## Dev`).
3. Under the hardest timing CI can produce (4x CPU throttling, the visibility select scrolled to the bottom of the viewport, Save clicked as soon as the waits allow), Save still submits. A second angler then sees the spot at `27.12, -82.65`. This test guards against regressions. It does not claim to reproduce the 2026-12-14 failure.
   Verify: e2e: `e2e/journeys.spec.ts` "spots: Save straight after choosing a visibility submits the form even when the menu is still closing" [journeys-desktop and journeys-mobile], `--repeat-each 20 --retries=0`: 20 of 20 on each project (recorded in `## Dev` and the PR).
4. The spot-privacy assertions are just as strong as before. Every existing `expect` in the spots journey stays: the exact pin for the owner; `27.12, -82.65` and no trace of the exact coordinates for the viewer, the visitor, the directory and `map_data`; delete. None is removed, weakened, given a longer timeout or wrapped in `toPass`/retry. There is no `test.skip`/`fixme`/`slow`, no `waitForTimeout` and no `retries`. Only the Save click line and its comment change. Nothing outside `e2e/` and `docs/test_reliability.md` changes.
   Verify: spec: `spec/test_reliability/hygiene_spec.rb` stays green. `bin/test-hygiene` (Lint workflow) passes on the changed `e2e/journeys.spec.ts`. `bin/tests-accompany-code --base origin/main` passes. `bin/risk-score` reports no `gate_integrity` (no `playwright.config.ts`, `.github/` or test-reliability script change, no test turned off). The diff of `e2e/journeys.spec.ts` is reviewed as well.

## Design decisions
1. **No fix is claimed.** The PR title, body, commit messages and doc row must not say the flake is fixed or its cause found. The PR body says: the menu-close lead was disproved by measurement (numbers from `## Dev`), and the PR adds instrumentation, so the next CI failure will show whether the click sent nothing or the request got no answer.
2. **Keep PR 307 as it is, on the same branch.** The deliverable is what is on `card/S2F-043-spot-privacy-journey-dropped-save` at 91229f7: `submitForm` in `e2e/support/journey.ts`, the self-test, the probe journey, the spots journey's Save through `submitForm` with its rewritten comment, and the doc rows. Further commits are only reviewer/QA fixes or a rebase on `main` after S2F-041 merges (both edit `e2e/journeys.spec.ts`). Do not open a new PR.
3. **`chooseOption` is not changed.** The lead was not proven, so there is no wait for the `closed` event. The spots journey's `md-menu.open === false` wait stays, with the comment PR 307 wrote, which says what was measured. The `toHaveJSProperty('value', 'public_spot')` check stays.
4. **`submitForm` contract.** It arms a one-shot `turbo:submit-start` listener (plus `submit` and `invalid` capture listeners) on the submitter's form, clicks once, and polls for `turbo:submit-start` within the expect timeout (overridable for the self-test only). On a miss it throws criterion 2's message with the earlier error as `cause`. It never re-clicks, never reads or prints field values, and is for Turbo forms only. In this card the spots journey's Save and the probe are its only users.
5. **Wait on real signals, never on time.** Allowed waits are events and state the components and Turbo publish (`opened`, `turbo:submit-start`, `toHaveJSProperty`, the flash text). No `waitForTimeout`, no `sleep-ok`, no `toPass` around the click, no `retries`, no second click.
6. **No config, gate or app changes.** `playwright.config.ts`, `.github/`, `bin/test-hygiene`, `bin/flake-detect`, `script/test_reliability/` and `app/` are not edited. If a reviewer finds one is needed, stop and set the card to `needs_scott` (gate_integrity), or write a new idea (app).
7. **Required deliverable: the `docs/test_reliability.md` rows.** The 2026-12-13 row is marked "Superseded by the row below", and the lost option click stays recorded as fixed by `chooseOption`. A new 2026-12-14 row records:
   - the symptom (dropped submit at journeys.spec.ts:279, Flake detection run 49332199945);
   - the cause as "Not proven", with the disproved lead and the measurements;
   - why the CI trace and server log could not be read;
   - the status "Open, instrumented", naming `submitForm` and the probe and journey numbers.
   It must not say "Fixed". Reviewer and QA check this row against the card. The PR is not done without it.
8. Keep `typeInto`, `expectFlash` and `whatThePageShows` unchanged. `submitForm` reuses `whatThePageShows` for its page summary. Their existing self-tests must still pass.

## Out of scope
- Finding or fixing the root cause of the 2026-12-14 dropped Save. When `submitForm` or `expectFlash` next fails on this journey in CI, the triager or maintainer writes a new health idea from that failure message, and that idea gets its own card.
- Changing `chooseOption` to wait for the `closed` event (the lead was disproved).
- Any app change, including `app/views/spots/_form.html.erb`, `md_submit`, `visibility_controller.js` and `SpotsController#update`.
- Changing `retries`, projects, timeouts or anything else in `playwright.config.ts` (gate_integrity, Scott only).
- Fixing Flake detection's repetition counting (I-032, needs Scott).
- Moving other form submissions in the e2e suite onto `submitForm`. A later card can do that.
- Replacing `md-outlined-select` or upgrading `@material/web`.
- Any change to spot visibility rules, coordinate fuzzing or `Spot#display_lat/display_long`.

## Notes for the developer
- Files (all already changed on PR 307): `e2e/support/journey.ts` (`submitForm`, right after `chooseOption`), `e2e/journeys.spec.ts` (self-test before the spots journey; spots Save ~316; probe after the spots journey), `docs/test_reliability.md` (Known flaky tests, 2026-12-13 and 2026-12-14 rows).
- Rebase: S2F-041 (and later S2F-042) edit the bite journey in `e2e/journeys.spec.ts`, far from these lines. Whichever merges second rebases. After a rebase, re-run criteria 1 to 3 once (`--repeat-each 2` is enough) and the CI gate.
- Local `bin/e2e` hard-codes the Azure and Content Safety stub URLs to port 4010. If another worktree holds that port, the skipper and logbook journeys fail for that reason alone (seen in `## Dev`). Run the `-g` filtered commands above, or wait for the port to be free.
- On the web the edit page stays at `/spots/<id>/edit` after a successful update (turbo_stream response). So `path /spots/9/edit` alone does not mean "not submitted"; `#flash: none` with no form errors does.
- Invariants: spot privacy (`display_lat/long`). The journey's fuzzing assertions are the point of the test and must stay exactly as strong (criterion 4). `ensure_eula!`: seeded anglers have already accepted the terms; do not bypass it. Prosopite: not touched (no controller change).
- Rules: `docs/test_reliability.md` rules 1, 2, 3 and 6. `bin/test-hygiene` enforces rules 1 to 3.
- QA/release step (after merge, not part of the PR's acceptance criteria): watch the next nightly Flake detection run on `main` (`.github/workflows/flake-detection.yml`). Until I-032 is fixed, read the job log for both repetitions of this test. Record the run id in `## QA` or `## Release`. If it fails at `submitForm`, the message says whether the click sent nothing. If it fails at `expectFlash` after `submitForm` passed, the request got no answer. Either way, that message is the evidence for the follow-up idea (Out of scope, first bullet).
- App map: the spots feature (`bin/app-map for e2e/journeys.spec.ts` -> spots, platform). No new files.

## Log
- 2026-12-16 refiner: created from I-031 (judge pick, health 3 of 3). One card: the probe, the fix and the doc row are one PR-sized change. No open questions.
- 2026-12-16 judge: revise (gate 1 round 1): (1) 7 criteria, cap is 6: move criterion 7 (next nightly Flake detection run after merge) out of the acceptance criteria into Notes as a QA/release step; it happens after the PR and cannot be verified in it. (2) Criterion 6 (docs/test_reliability.md row) has no test Verify: move it into Design decisions as a required deliverable (as done for S2F-039's registry line), keeping its exact content rules. (3) Criterion 4: name the spec, not only the review: Verify `spec/test_reliability/hygiene_spec.rb` / `bin/test-hygiene` plus `bin/risk-score` no gate_integrity; keep the diff-review sentence. Judge filled overlaps [S2F-041, S2F-042]. Everything else stands: real-signal waits only, no playwright.config.ts or .github edits, privacy assertions unchanged, app fix only if the probe pins it.
- 2026-12-16 refiner: revised (gate 1 round 1): (1) moved old criterion 7 (post-merge Flake detection run) to Notes as a QA/release step; (2) moved old criterion 6 (`docs/test_reliability.md` row) into Design decisions as required deliverable 8, content rules unchanged; (3) criterion 4 now verifies with `spec/test_reliability/hygiene_spec.rb` / `bin/test-hygiene` plus `bin/risk-score` no gate_integrity, diff review kept. Now 5 criteria. No open questions.
- 2026-12-16 judge: approve (gate 1 round 2): all three round-1 fixes landed; 5 observable criteria with real Verify paths (e2e/journeys.spec.ts both journeys projects, spec/test_reliability/hygiene_spec.rb, bin/test-hygiene, spec/system/spots_spec.rb, bin/e2e passes --repeat-each through); no migration, flag none (test-only unless criterion 5 pins the app, then an unflagged restore of the existing Save named in the PR), hard_stop [] (no playwright.config.ts/.github/test-reliability gate edits; design decision 5 stops at needs_scott if one is needed); invariants named (spot privacy, ensure_eula!, prosopite).
- 2026-12-16T01:00Z orchestrator: approved -> in_dev; developer spawned on card/S2F-043-spot-privacy-journey-dropped-save.
- 2026-12-16T01:45Z orchestrator: PR 307 opened (head 91229f7, CI gate green). Developer could not reproduce the card's lead (criterion 2 not met; PR is instrumentation only). blocked -> judge mode blocked.
- 2026-12-16 judge: re-refine (mode blocked): the menu-close lead was disproved (30 throttled click-timing probes, 40/40 journey and probe runs before and after), so criterion 2 cannot be met as written; the instrumentation in PR 307 (submitForm failing at the click, self-test, probe, doc row "Open, instrumented") is worth shipping because the next CI failure will then say whether the submit never started or the server never answered. Re-cut the criteria to what PR 307 proves, keep the same branch/PR, no fix claimed; the root cause stays open in docs/test_reliability.md and becomes a new health idea when submitForm or expectFlash next fails in CI.
- 2026-12-16 refiner: re-refined (mode blocked, round 2): criteria re-cut to what PR 307 (91229f7) proves. (1) spots journey passes with Save through `submitForm`; (2) `submitForm` fails at the click, names it, one click (self-test); (3) the throttled probe is kept as a regression guard, with no claim that it reproduces the failure; (4) privacy assertions unchanged plus hygiene/risk-score. Dropped the old "reproduce the cause" and "app fix if pinned" criteria. Design decisions: no fix claimed, same branch/PR, `chooseOption` unchanged, doc row "Open, instrumented" (not "Fixed"). Root cause is Out of scope: a follow-up idea when CI next fails. Title reworded; path, branch and pr kept. 4 criteria. No open questions.
- 2026-12-16 judge: approve (gate 1 after blocked re-refine): 4 observable criteria, each with a real Verify (self-test and probe exist by those names in e2e/journeys.spec.ts at 91229f7, both journeys projects in playwright.config.ts, spec/test_reliability/hygiene_spec.rb, bin/test-hygiene, bin/tests-accompany-code, bin/risk-score); no fix claimed; diff touches only e2e/ and docs/test_reliability.md (only the Save click and its comment removed from the spots journey, every privacy expect kept); doc row reads "Not proven" / "Open, instrumented"; flag none, hard_stop [], no migration; invariants named (spot privacy, ensure_eula!, prosopite). PR 307 goes to review as is.
- 2026-12-16T02:20Z orchestrator: approved after re-refine; PR 307 (91229f7) to in_review.
- 2026-12-16T02:35Z orchestrator: review changes round 1 (submitForm misreports submit when a form listener stops propagation; self-test does not pin the message parts). attempts.review 1; fresh developer.
- 2026-12-16T02:55Z orchestrator: review fix pushed (7ff6d0f, CI gate green); back to in_review.
- 2026-12-16T03:05Z orchestrator: re-review approved at 7ff6d0f; in_qa.
- 2026-12-16T03:40Z orchestrator: QA pass (head 78c616f, QA test-only commit); in_checks. Only Risk applies (e2e/ and docs only).
- 2026-12-16T03:50Z orchestrator: Risk auto_merge/low at 78c616f (CI gate success); branch 4 behind main (S2F-041), merge-tree clean: merge-conflict-resolver catch-up before release.
- 2026-12-16T04:05Z orchestrator: catch-up merged main (02a6b65, CI gate green), not clean (journeys.spec.ts changed on main); back to in_review, then QA and Risk again.
- 2026-12-16T04:20Z orchestrator: re-review approved (diff identical) and QA pass at 02a6b65; in_checks. Releases after S2F-042 (oldest ready first); will need another catch-up then.
- 2026-12-16T04:45Z orchestrator: second catch-up to d265ebd (7a448bb, CI gate green), not clean (journeys.spec.ts); in_review, QA and Risk again.
- 2026-12-16 QA round 2: pass on catch-up merge 02a6b65 (no new commits).
- 2026-12-16 QA: pass; added test "submitting helper is not fooled by another form starting a submission" (78c616f, test-only).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/307 (head 91229f7, branch card/S2F-043-spot-privacy-journey-dropped-save)
- **Result: the cause was not reproduced, and nothing is fixed.** (Round 0 text below uses the card's old numbering: "Criterion 2 is not met" was the old reproduce criterion.) The PR adds `submitForm`, which makes a repeat of the failure name its cause, plus the evidence and the doc row. The judge or Scott needs to decide whether that is enough for this card or whether it goes back to the refiner.
- Quick checks (2026-12-16): `bin/verify --fast` passed, `bin/lint` passed, `bin/tests-accompany-code --base origin/main` passed (no app change), `bin/test-hygiene` clean, `spec/test_reliability/hygiene_spec.rb` 11/11, `bin/app-map --check` OK. CI gate on 91229f7: green (2026-12-16 01:43Z).
- Red first:
  - `bin/e2e --no-build e2e/journeys.spec.ts -g "submitting helper names" --retries=0` (commit be9fea6, `submitForm` only clicking): `Error: expect(received).rejects.toThrow()` / `Received promise resolved instead of rejected` (desktop and mobile).
  - Probe "spots: Save straight after choosing a visibility submits the form even when the menu is still closing" never went red: 40/40 passed on main code (`--repeat-each 20 --retries=0`).
- What I measured (the lead was disproved):
  - Every event was logged in the page (pointer/mouse/click targets, `opened`/`closing`/`closed`, `submit`, `turbo:submit-start`, scroll, Save and menu rects). I ran it at 1x, 4x and 6x CPU throttling, with the select where the page puts it and scrolled to the bottom of the viewport, at both projects.
  - I also swept the Save click from 0 to 160 ms after `closing`, at 1x and 4x. All 30 runs submitted (`submit`, then `turbo:submit-start` within 15 ms), including clicks during the close animation.
  - Desktop: the closing menu covers Save (menu y 536 to 720, Save y 644 to 684). Playwright's hit-target check holds the click until the menu has gone.
  - `md-menu.open` does turn false at the start of the close animation (`beforeClose`). That does not lose the click.
  - The CI trace could not be fetched (the artifact blob host is blocked by the session proxy) and the CI server log is not kept, so "no request sent" and "request got no answer" cannot be told apart for the 2026-12-14 run.
- e2e results (local `bin/e2e`, 4 workers, `--retries=0`):

  | Run | Before | After |
  | --- | --- | --- |
  | Spots journey, `--repeat-each 20` per project | 40/40 | 40/40 |
  | Probe, `--repeat-each 20` per project | 40/40 | 40/40 |
  | Self-test | red (above) | green on both projects |
  | Whole journeys file, `--repeat-each 2` | n/a | spots journey, probe and self-test all passed* |

  \* The skipper and logbook journeys failed in that run only because I put the stubs on port 4043 (S2F-041 was using 4010), and `bin/e2e` hard-codes the Azure and Content Safety URLs to 4010.
- Criteria:
  1. Met locally: journey and probe 20/20 per project, before and after.
  2. **Not met.** The probe never failed on main.
  3. Met: the self-test passes and `submitForm` is on the spots journey's Save.
  4. Met: every `expect` kept, only the Save click changed, hygiene clean, `playwright.config.ts` untouched.
  5. n/a: no lost click that a person could hit was found (measurements above).
- (Old numbering) Design decision 3 was not applied: `chooseOption` was not changed, because the lead was not proven. The `open === false` wait stays, with its comment rewritten to say what I measured.
- Files: `e2e/support/journey.ts` (`submitForm`), `e2e/journeys.spec.ts` (self-test, probe, spots Save through `submitForm`, rewritten comment), `docs/test_reliability.md` (2026-12-13 row now "Superseded by the row below"; new 2026-12-14 row, status "Open, instrumented").
- For the reviewer: on failure `submitForm` prints only field names, never values, then `whatThePageShows`. It is written for Turbo forms; a non-Turbo form would navigate away and fail differently (it is not used on one).
- Round 1 (review findings, 2026-12-16), head 7ff6d0f:
  1. Fixed. (a) `submitForm` now hears `submit` and `invalid` (and `turbo:submit-start`) in the capture phase on `window`, filtered to its form, so a form-level listener that stops the event cannot hide it; all listeners are removed in a `finally` after the poll. (b) The self-test keeps its form-level `stopImmediatePropagation` cancel and now asserts `submit event: fired; invalid fields: none`. (c) New e2e "submitting helper names the invalid fields of a form the browser refused to submit": empty required name plus a pattern-failing description; asserts `submit event: not fired; invalid fields: spot[name], spot[text]` and that the description's value is not in the message.
  - Optional items: PR 307 body rewritten to the re-cut 4 criteria (PATCH, attribution lines kept); old-numbering lines above marked; listeners removed (part of 1a).
  - Red first: `bin/e2e e2e/journeys.spec.ts -g "submitting helper" --retries=0` at 7591e61 (old `submitForm`): `Expected substring: "submit event: fired; invalid fields: none"` / `Received string: "... submit event: not fired; invalid fields: none)"` (desktop and mobile). The invalid-fields case passed on the old helper (its form-level `invalid` listener already worked); it pins the part of criterion 2 that had no assertion.
  - e2e at 7ff6d0f: `bin/e2e --no-build e2e/journeys.spec.ts -g "spots: |submitting helper" --retries=0 --repeat-each 20`: 160/160 (spots journey, probe, both self-tests, 20 per project).
  - Quick checks (2026-12-16): `bin/verify --fast`, `bin/lint`, `bin/test-hygiene`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check` passed; `spec/test_reliability/hygiene_spec.rb` 11/11 (run with `-r ./spec/rails_helper.rb`: alone it errors in `spec_helper.rb` on `DatabaseCleaner`, same on 91229f7, unrelated). No SPEC_CLOCK runs: no RSpec spec added.
  - Files: `e2e/support/journey.ts`, `e2e/journeys.spec.ts`.
  - CI gate on 7ff6d0f: green (2026-12-16 02:28Z).

## Review
History: round 1 on 91229f7: changes (1 finding: self-test did not pin the submit/invalid parts of the message, and a form-level listener could hide the submit event). Round 2 on 7ff6d0f: approve, no findings. Round 3 (this one): diff-identity check after the catch-up merge, on 02a6b65.

Diff identity: same
- old base dcf8ab898cacbd82deb4b49fed036d75be02dd0d .. old head 78c616f99573439329473e8d835aa4b9141b1b99
- new main 021085eb768313b69deccd00232bbd582ac9e8ba .. new head 02a6b65093295d7974da5f7726968c94001ff4cb
- `diff <(git diff old-base old-head | grep -v '^index ') <(git diff new-main new-head | grep -v '^index ')` is empty. merge-base(new main, new head) = 021085e. The merge parents are 78c616f and 021085e. Files: `docs/test_reliability.md`, `e2e/journeys.spec.ts`, `e2e/support/journey.ts` (193+/6-).
- CI gate on 02a6b65: completed, success.

Verdict: approve

No findings.

QA commit 78c616f, which came after the round-2 approval, was also read. It is test-only (`e2e/journeys.spec.ts` +30): "submitting helper is not fooled by another form starting a submission". It dispatches `turbo:submit-start` from a different form, and it asserts the rejection and the exact message (`no turbo:submit-start; submit event: fired`). It weakens nothing and changes no helper. It uses fixture coordinates on a private spot, and only the owner sees them. The rest of the round-2 notes still apply. No new route or file, so the app map and `route_coverage.yml` are unaffected. No `.github/` or gate-script change, so no gate_integrity.

Optional: none.

Review-only principles: 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (self-tests red at be9fea6/7591e61; QA's test was red against the filter-removed mutant, per ## QA; no stub replaces `submitForm`) · 10 n/a · 11 n/a (no new UI; journeys run at both viewports) · 12 ok

## QA
History: round 1 on 7ff6d0f, pass, with QA's test-only commit 78c616f. Round 2 (this one) on the catch-up merge 02a6b65093295d7974da5f7726968c94001ff4cb.

Worktree /home/user/wt/S2F-043, local `bin/e2e` (PORT=3143, stubs 4143, backdoor 4144, smtp 4145, `PLAYWRIGHT_BROWSERS_PATH=/tmp/pw043`), `--retries=0`. Flag: none. iOS: false.
The merge changed nothing in the card's own lines. The `+`/`-` lines of `git diff origin/main...HEAD -- e2e docs` are identical to the card's delta at 78c616f. `origin/main` (021085e) is an ancestor of the head. The diff is still 3 files and 199 lines.

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Spots journey passes with Save through `submitForm` | pass | `bin/e2e e2e/journeys.spec.ts -g "spots: \|submitting helper" --retries=0 --repeat-each 5`: 50/50 passed. That includes "spots: private stays private, public is fuzzed for everyone else, delete" 5/5 on journeys-desktop and 5/5 on journeys-mobile. The card's Notes ask for `--repeat-each 2` after a rebase. CI `Playwright e2e` passed on 02a6b65. |
| 2 | A click that starts no submission fails at the click with the named message, and clicks once | pass | The same run: "submitting helper names a click that did not submit the form", "...names the invalid fields of a form the browser refused to submit" and "...is not fooled by another form starting a submission" (QA, round 1) each passed 5/5 per project. |
| 3 | Throttled probe: Save still submits, viewer sees `27.12, -82.65` | pass | "spots: Save straight after choosing a visibility submits the form even when the menu is still closing": 5/5 per project in the same run. |
| 4 | Privacy assertions as strong as before; only `e2e/` and the doc change | pass | The only `-` lines in the journeys diff are the import line, the Save click and its 3-line comment. Every privacy `expect` is kept. The branch adds no `waitForTimeout`, `toPass`, skip, fixme, slow or retries. The `toPass` at line 339 and the sleeps come from main. `spec/test_reliability/hygiene_spec.rb`: 11/11. `bin/test-hygiene`: clean. `bin/tests-accompany-code --base origin/main`: "No behaviour change in app/ or lib/". `bin/risk-score`: `auto_merge (tier low, 6 structural points, 3 files, 199 lines)`, no gate_integrity. |

Merged file as a whole: `bin/e2e e2e/journeys.spec.ts --retries=0` (one pass): 34 passed and 4 failed. The 4 failures are skipper and logbook on both projects, and the cause is local only. `bin/e2e` hard-codes the Azure and Content Safety stub URLs to port 4010, so with stubs on 4143 Skipper answers "hit a snag" and no moderation call arrives (same as `## Dev`). They are not caused by this card, and CI `Playwright e2e` on the head is green. The S2F-041 bite journey that came in with the merge passed locally.
CI on 02a6b65: `CI gate` success. `Playwright e2e`, `Tests accompany code`, `ERB lint + migration guard + test hygiene`, `ESLint + tsc` and `Vitest` all succeeded.
Design decision 7 (doc rows): unchanged by the merge, so the round-1 check stands.
Unhappy paths: none apply (no `app/` change). Mobile is covered by journeys-mobile. SPEC_CLOCK: n/a (no RSpec spec changed). Mutation: n/a (no listed file).
Ran: `bin/verify --fast` (passed: 1994 examples, 0 failures, 63 pending) and `bin/spec-for --no-system` (passed), plus the e2e runs and checks above. The full `bin/verify` was not run; the CI gate covers it.
No new commits from QA in this round. The head is unchanged at 02a6b65.
Post-merge (release step, from Notes): read the next nightly Flake detection run on main for both repetitions of the spots journey, and record the run id.

Verdict: pass

## Risk
History: first scoring, on 78c616f.

Verdict: auto_merge
Tier: low. Structural points: 6 (size only; 3 files, 199 lines: `e2e/journeys.spec.ts`, `e2e/support/journey.ts`, `docs/test_reliability.md`).
Hard stops: none (no `gate_integrity`: no `playwright.config.ts`, `.github/` or script change, no test turned off).
Coverage: changed-line coverage 100.0% (0/0 executable Ruby lines; no `app/` or `lib/` change), tier needs 80%. Full suite on 78c616f without system specs (cloud session, no Chrome): 4655 examples, 0 failures, 63 pending; line coverage 97.54%. The e2e specs this card changes run in the CI `e2e` job.
CI: `CI gate` on 78c616f: completed, success (27 check runs).
Branch state: 5 ahead and 4 behind `origin/main` (S2F-041 021085e merged). A trial merge (`git merge-tree`) is clean, with no conflict in `e2e/journeys.spec.ts`. The CI result is for the unrebased head; a merge is fine, and a rebase would need criteria 1 to 3 re-run once (`--repeat-each 2`).
Gaps: none. (QA's non-blocking note about `submitForm` listener cleanup is not a risk gap.)

## Conflicts
History: first catch-up, 2026-12-16 (main at S2F-041 merge 021085e; merge 02a6b65, no conflicts, not clean because of shared `e2e/journeys.spec.ts`, CI gate success). Second catch-up, 2026-12-16 (main at S2F-042 merge d265ebd), below.

Merge `origin/main` into the branch (no rebase, no force-push): no conflicts. Merge commit 7a448bb (`Merge origin/main into card/S2F-043-spot-privacy-journey-dropped-save`), pushed.
- Shared file: `e2e/journeys.spec.ts`. Main (S2F-042) changed the bite mode journey's confirmations from snackbars to the tally card's `.m3-bite-mode__last-action` line and added the "bite mode: fast taps leave the Log and Done buttons clickable" journey (with a new `bite_history` e2e backdoor command). This branch (S2F-043, PR 307) added the `submitForm` self-tests, the probe and the spots journey's Save through `submitForm` (~205-470). These are separate hunks and git merged them on its own. Both sides' tests are kept unchanged. Main's other files (bite mode controller/views/SCSS, backdoor, request specs) are not in this card's diff.
- Quick checks on 7a448bb: `bin/verify --fast` passed (1994 examples, 0 failures, 63 pending); `bin/lint` passed. Criteria 1 to 3 re-run: `bin/e2e e2e/journeys.spec.ts -g "spots: |submitting helper|bite mode" --repeat-each 2 --retries=0` 28/28 (spots journeys, probe, three submitting-helper self-tests and both bite mode journeys, 2 runs each on journeys-desktop and journeys-mobile).
- Catch-up: not clean. The merge had no conflicts, and `git diff <old base> <old head>` equals `git diff <new main> <new head>` (apart from `index` lines). It is not clean because `e2e/journeys.spec.ts` is both in the card's diff and among the files main changed since the old base.
  - old base 021085eb768313b69deccd00232bbd582ac9e8ba
  - old head 02a6b65093295d7974da5f7726968c94001ff4cb
  - new main d265ebd2b61318bee975967c9f495d8ec5f56ecf
  - new head 7a448bb292b3d0dd0816b675319f5c0727c0c90f
- CI gate on 7a448bb: completed, success (2026-12-16T03:42:06Z)

Verdict: resolved

