---
id: S2F-042
title: Bite mode, quick taps no longer stack snackbars over the Log and Done buttons
status: released                # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-026             # the work/ideas.md entry this came from
branch: card/S2F-042-bite-mode-no-snackbar-pileup
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: bite_mode         # the original card's flag (S2F-039); this card adds no flag of its own
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-041, S2F-043]  # judge 2026-12-16: S2F-041 = I-027 (shares controller respond_with_tally, _tally/create/undo views, bite_mode_spec.rb and the bite journey: run after S2F-041 merges, rebased); S2F-043 = I-031 (spots journey only)
fixes_release: S2F-039  # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 1      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts"). I-026 has no "Release attempt:" line (S2F-039 was held at admins by flag-rollout, not rolled back); this is the first fix round for S2F-039's bite screen
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 308
---

## Why
Bite mode (S2F-039, released v165, flag `bite_mode` at admins) answers every tap with a
"Logged <species>." snackbar prepended into the fixed `#flash` overlay
(`app/views/bite_mode/create.turbo_stream.erb`, same in `undo.turbo_stream.erb`). Each
snackbar stays at least 5 seconds (`removals_controller.js` MIN_DELAY) and takes taps
(`.m3-snackbar { pointer-events: auto }`), and `#flash` grows upward from the bottom of the
viewport. In a hot bite they stack: in the flag-rollout anglers review of `bite_mode`
admins -> pct:25 (2026-12-14, held), on a Pixel 7 five snackbars covered the Other-species
"Log" button and "Done", so the next fish could not be logged for about 5 seconds; on
desktop they covered "Done". This blocks `bite_mode` going to 25% (I-026, judge
2026-12-16 health pick 2 of 3).

The tally already changes in place on every tap, so the fix moves the one-line
confirmation into the page flow (inside the tally card) and stops bite mode writing into
`#flash` on success. Built from the code above, not from the idea's wording (Source:
release, `docs/untrusted_input.md`).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. On a phone (Pixel 7) and on desktop, after an angler taps three different species buttons in quick succession and then logs a species through "Other species", no snackbar is shown on the bite page, the tally card shows "Logged <that species>." as one line under the tally, and the Other-species "Log" button and "Done" can be clicked straight away (nothing lies on top of them).
   Verify: e2e: `e2e/journeys.spec.ts` "bite mode: fast taps leave the Log and Done buttons clickable" (runs in journeys-desktop and journeys-mobile/Pixel 7; asserts `#flash .m3-snackbar` count 0, the in-tally line text, and `click({ trial: true })` on the Other "Log" button and on "Done" right after the last tap, then a real Log click updates the tally)
2. A bite-mode log answers its turbo stream with a replace of `#bite_tally` that contains "Logged <species>." and no stream targeting `flash`; each further log replaces that line, so the page never shows more than one confirmation. A double tap within 3 seconds still logs one catch and shows no new "Logged" line.
   Verify: integration: `spec/requests/bite_mode_spec.rb` "answers with a turbo stream that replaces the tally" (now: no `target="flash"` stream, "Logged Bluegill." inside the bite_tally stream), new "a second log replaces the confirmation line instead of adding one", existing "a repeat tap within 3 seconds logs one catch" unchanged
3. "Undo last" answers with a replace of `#bite_tally` that contains "Removed the last catch." and no stream targeting `flash`; undo with nothing to undo shows no line and no snackbar.
   Verify: integration: `spec/requests/bite_mode_spec.rb` "undo deletes the newest session catch only" (now also: no `target="flash"` stream, line inside bite_tally) and "undo with an empty session deletes nothing" (no line) · e2e: the existing journey "bite mode: log three fish in three taps, undo one, the logbook keeps them private" asserts the undo line in `#bite_tally` instead of `expectFlash`
4. The plain-HTML and Turbo Native (iOS app) paths redirect back to the bite page for the same session with no flash notice, so the reloaded page shows no snackbar; the tally on that page shows the change.
   Verify: integration: `spec/requests/bite_mode_spec.rb` "redirects an HTML request back to bite mode with a notice" renamed "redirects an HTML request back to bite mode without a snackbar" (`flash[:notice]` nil), the undo HTML redirect example likewise, and new "redirects the iOS app back to bite mode without a snackbar" (POST with the Turbo Native user agent, as `native_ua` in `spec/requests/bite_mode_qa_spec.rb`: 303 to the bite page, `flash[:notice]` nil)
5. Refusals keep their current answer: a not-owned or missing spot, unknown `fish_id` or flag off still answers 404, and the turbo-stream 404 still shows the "Record not found" alert snackbar.
   Verify: integration: `spec/requests/bite_mode_spec.rb` refusals block and "answers 404 for a missing species and writes nothing" unchanged and green
6. The post-deploy gate and the Sentry watch pass for this card's release.
   Verify: release-watcher: `bin/post-deploy-check` + Playwright smoke gate run on the release, `bin/release-watch watch <sha>` healthy for 30 minutes

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- The confirmation lives in the tally partial: `bite_mode/_tally.html.erb` takes a new optional local `last_action` (default `nil`) and, when present, renders it as one `<p class="md-typescale-body-medium m3-bite-mode__last-action">` inside `#bite_tally`, under the summary. It is in-flow (no `position: fixed/absolute`), so it can never cover a control. `show.html.erb` renders the partial without it.
- `create.turbo_stream.erb` and `undo.turbo_stream.erb` keep exactly one action, `turbo_stream.replace 'bite_tally'`, passing `last_action:`; the `turbo_stream.prepend 'flash'` block is removed from both.
- `BiteModeController#respond_with_tally(notice)` keeps its signature: on the turbo-stream branch it assigns the message to `@last_action` (no `flash.now[:notice]`); on the Turbo Native and HTML branches it redirects with no `notice:`. Message texts are unchanged: "Logged <species>." and "Removed the last catch."; nil (duplicate tap, empty undo) renders no line.
- Keep the summary's existing `role="status"`; the last-action line carries no role of its own (the replaced tally card is the announcement; do not add a second live region).
- `bite_not_found` is unchanged: errors still interrupt through `#flash` with `role="alert"`.
- No change to the shared `#flash` overlay, `_snackbar.scss`, `layouts/_flash_messages.html.erb` or `removals_controller.js`: other pages keep their snackbars.
- SCSS: add only `.m3-bite-mode__last-action` (margin 0, full row width via `flex-basis: 100%`, `color: var(--md-sys-color-on-surface-variant)`) to `components/_bite_mode.scss`.
- The new Playwright test taps three different species buttons (the top three in the species list) so the 3-second double-tap guard does not swallow any; it waits for each tap's tally update before the next (no sleeps), then logs via "Other species". "Quick succession" means within the snackbar's 5-second lifetime, which the old code would have stacked.
- Update the existing bite journey's two `expectFlash` calls ("Logged Largemouth Bass.", "Removed the last catch.") to assert the line in `#bite_tally`; this is the intended behaviour change, not a loosened test. Every other assertion in that journey stays.
- `docs/app_map.yml`: no new files, so no map change; update the `catches` feature `notes` only if they mention the bite-mode snackbar.

## Out of scope
- Changing snackbar behaviour anywhere else in the app (global `#flash` position, stacking limit, dismiss timing).
- The bait the bite screen saves (I-027, its own card).
- Any new route, param, flag, migration or native iOS change.
- Widening `bite_mode` past admins: flag-rollout does that after this card and the I-027 card are released.

## Notes for the developer
- Files: `app/controllers/bite_mode_controller.rb` (`respond_with_tally` only), `app/views/bite_mode/{_tally.html.erb,create.turbo_stream.erb,undo.turbo_stream.erb}`, `app/assets/stylesheets/components/_bite_mode.scss`, `spec/requests/bite_mode_spec.rb`, `e2e/journeys.spec.ts`.
- Red first: the new Playwright test fails on main at the `#flash .m3-snackbar` count (several present) or the trial click (snackbar intercepts pointer events); the request examples fail on the `target="flash"` stream and on `flash[:notice]`.
- Invariants: spot privacy (the page still shows the spot by name only, no coordinates); `ensure_eula!` and `authenticate_user!` stay on (nothing skipped); N+1 (no new queries; the partial reads the same `bite_session`); catches stay private. No Skipper or feed code touched.
- `click({ trial: true })` runs Playwright's actionability checks, including that the element receives the pointer event, without clicking; use it rather than bounding-box maths.
- I-027's card also edits the bite views and `spec/requests/bite_mode_spec.rb`; whichever merges second rebases (the tally partial's locals are the likely conflict).

## Log
- 2026-12-16 refiner: created
- 2026-12-16 judge: approve (gate 1 round 1). 6 observable criteria, real Verify paths (bite_mode_spec.rb examples at :147, :164, :171, :197, :228, :244, :255 exist; new Playwright test in e2e/journeys.spec.ts runs on journeys-desktop and journeys-mobile/Pixel 7), UI only, no route/param/flag/migration, stays within I-026's evidence; flag bite_mode, hard_stop [] correct. Serial: start after S2F-041 merges and rebase on it (same partial locals, streams, controller method, spec file and bite journey). The existing "redirects the iOS app back to bite mode too" example may be renamed rather than duplicated.
- 2026-12-16T03:05Z orchestrator: S2F-041 merged (021085e); approved -> in_dev, developer spawned on card/S2F-042-bite-mode-no-snackbar-pileup from main with S2F-041.
- 2026-12-16T03:40Z orchestrator: PR 308 opened (head ca16033, CI gate green); in_review.
- 2026-12-16T03:50Z orchestrator: review approved at ca16033; in_qa.
- 2026-12-16T04:05Z orchestrator: QA pass (head 064ba0a, QA test-only commit); in_checks: Risk, Visual, Privacy.
- 2026-12-16T04:20Z orchestrator: gate 2 at 064ba0a: Risk auto_merge/low (3/3, CI gate success), Visual pass, Privacy clean. ready_to_release.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/308 (branch `card/S2F-042-bite-mode-no-snackbar-pileup`, from origin/main 021085e with S2F-041; head ca16033)
- Quick checks (2026-12-16): `bin/verify --fast` pass, `bin/lint` pass, `bin/tests-accompany-code --base origin/main` ok, `bin/changed-lines-coverage --only ruby` 3/3 lines, 2/2 arms, `bin/app-map --check` OK. `yarn test` not needed (no `app/javascript/` change).
- SPEC_CLOCK: `bite_mode_spec.rb` + `bite_mode_qa_spec.rb` 69 examples, 0 failures at utc-midnight, month-end, year-end, leap-day.
- CI gate: green on head ca16033 (2026-12-16; every check success or not applicable)
- Red first (failing specs committed alone in 6adf619 and 024f079, code in ca16033):
  - `bin/rspec spec/requests/bite_mode_spec.rb` -> 46 examples, 7 failures. Failure lines:
    - "answers with a turbo stream that replaces the tally": `expect(streams.map ...).to eq([%w[replace bite_tally]])` (flash prepend present)
    - "a second log replaces the confirmation line instead of adding one": `expect(last_action_lines).to eq(['Logged Largemouth Bass.'])` (no line)
    - "redirects an HTML request back to bite mode without a snackbar" (create): `expect(flash[:notice]).to be_nil`
    - "redirects the iOS app back to bite mode without a snackbar": `expect(flash[:notice]).to be_nil`
    - "undo deletes the newest session catch only": `expect(streams.map ...).to eq([%w[replace bite_tally]])`
    - "redirects an HTML request back to bite mode without a snackbar" (undo): `expect(flash[:notice]).to be_nil`
    - "redirects the iOS app back to bite mode without a snackbar after undo": `expect(flash[:notice]).to be_nil`
  - `bin/e2e e2e/journeys.spec.ts -g "fast taps"` (old app code) -> desktop and mobile: `expect(received).toBe(expected) Expected: 0 Received: 4` (4 snackbars in `#flash`). With that count removed, the trial click failed too: `locator.click: Timeout 2000ms exceeded ... m3-snackbar ... from <div id="flash"> subtree intercepts pointer events`.
  - `bin/e2e e2e/journeys.spec.ts -g "log three fish"` (old app code) -> desktop and mobile: `expect(locator).toHaveText(expected) failed Expected: "Logged Largemouth Bass." Error: element(s) not found` (`#bite_tally .m3-bite-mode__last-action`).
- bin/e2e (2026-12-16, with the code): `bin/e2e e2e/journeys.spec.ts -g "bite mode"` 4 passed (desktop + mobile); `--repeat-each 3` 12 passed. Run on ports PORT=3042 / E2E_STUB_PORT=4042 / E2E_BACKDOOR_PORT=4043 / E2E_SMTP_PORT=4044 because S2F-043's QA was using 3000/4010.
- Files: `app/controllers/bite_mode_controller.rb` (`respond_with_tally` only), `app/views/bite_mode/{_tally.html.erb,create.turbo_stream.erb,undo.turbo_stream.erb}`, `app/assets/stylesheets/components/_bite_mode.scss` (`.m3-bite-mode__last-action`), `spec/requests/bite_mode_spec.rb`, `e2e/journeys.spec.ts`, `e2e/support/backdoor.rb`, `e2e/support/backdoor/commands.rb`, new `e2e/support/backdoor/bite_history.rb`.
- For the reviewer:
  - New e2e-only backdoor command `bite_history` (in its own file; `commands.rb` was at the ModuleLength limit). The e2e catalog holds only Largemouth Bass from `BiteModeSpecies::FALLBACK`, so without it the bite page shows one button and the journey could not tap three different species. The command creates three run-named species, each caught once at the spot a day ago, private and outside the session. It is test-only, behind the E2E boot guard like the other commands.
  - The snackbar count in the new journey is a single `count()`, not `toHaveCount(0)`. A retrying assertion waits out the snackbars' 5 seconds and passed on the old code (seen in my first red run).
  - The partial reads `local_assigns[:last_action]`, so `show.html.erb` and every other render still need no change. The line has no role; the summary keeps its `role="status"`.
  - Card criterion 4 asked for a "new" iOS example; I renamed the existing "redirects the iOS app back to bite mode too" (the judge allowed this) and added an iOS undo example. I also added "a turbo-stream 404 still shows the Record not found alert snackbar" to pin criterion 5.
  - `docs/app_map.yml`: the `catches` notes do not mention the snackbar, so no change. The new backdoor file is not a watched path (`bin/app-map --check` OK).

## Review
Round 1 (2026-12-16, reviewer): main 021085eb768313b69deccd00232bbd582ac9e8ba, head ca1603355670ddac49b34778d53aff2cce28c9ce (merge-base = main).

Verdict: approve

Findings: none blocking.

Checked:
- Criteria 1-5 implemented as the design decisions say: `respond_with_tally` keeps its signature, sets `@last_action` on the turbo-stream branch, redirects with no `notice:` on the native and HTML branches (bite_mode_controller.rb:90-97); both streams hold one `replace 'bite_tally'` passing `last_action:`; the partial renders one in-flow `<p class="md-typescale-body-medium m3-bite-mode__last-action">` with no role and the summary keeps `role="status"`; SCSS adds only `.m3-bite-mode__last-action`. `bite_not_found`, `#flash`, `_snackbar.scss`, `removals_controller.js` untouched.
- Tests: request specs for the tally-only stream, a second log replacing the line, duplicate tap (no line), undo and empty undo, HTML and iOS redirects with `flash[:notice]` nil for create and undo, plus a pin on the turbo-stream 404 alert. New journey runs desktop + Pixel 7; its snackbar count is a single `count()` (a retrying `toHaveCount(0)` would wait out the 5 s and pass on old code; reasoning is correct) and uses `click({ trial: true })` on Log and Done. Existing journey's two `expectFlash` calls swapped for the in-tally line as the card directs; no other assertion loosened, nothing deleted or skipped.
- Test-first: 6adf619 and 024f079 (tests, backdoor) precede ca16033 (code); `## Dev` has Red first lines for each failing example and both journeys.
- Scope: the e2e backdoor command `bite_history` (e2e/support/backdoor/bite_history.rb, commands.rb, backdoor.rb) is outside the card's file list but is test-only support behind the E2E boot guard, needed so the journey can tap three different species buttons; no app route, param, flag, env var, outbound host or surface added. Acceptable under check 7 (Source: release).
- Invariants: no coordinates rendered, owner scoping and `authenticate_user!`/`ensure_eula!` unchanged, no new queries, catches stay private. `last_action` is ERB-escaped. `docs/app_map.yml` notes do not mention the snackbar, so no change needed; `bin/app-map --check` green in CI.
- CI: `CI gate` success on ca16033 (all checks success; "Already passed on its pull request?" skips are the gate's own dedupe jobs).

Optional:
- e2e/support/backdoor/bite_history.rb:18 creates run-named `Fish` rows in the shared e2e catalog; harmless today (repeat-each 3 green), but a later journey that picks "the first species" from the Other select could see them.

Review-only principles: 1 ok · 2 n/a · 3 n/a (no disabled checks) · 4 n/a · 5 ok (only success paths changed; the turbo-stream 404 still answers a stream) · 6 n/a · 7 n/a · 8 n/a · 9 ok (each new example fails on main per Red first; no stub of the thing under test, only the existing flag stub in refusals) · 10 ok (no new way to see or act on content) · 11 ok (in-flow full-row line; journey runs journeys-mobile Pixel 7; no new system spec) · 12 ok

## QA
History: 2026-12-16 round 1 (QA at ca16033, test-only push 064ba0a): pass.

Head tested: ca1603355670ddac49b34778d53aff2cce28c9ce (app code). QA pushed a test-only commit, 064ba0ad04e89ae071e6cd25bf4d4cdb622b7976 (`spec/requests/bite_mode_qa_spec.rb` only), so the risk score needs re-running on the new head.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | No snackbars after fast taps on Pixel 7 and desktop; one line in the tally; Log and Done clickable | pass | `bin/e2e e2e/journeys.spec.ts -g "bite mode"` gives 4 passed (journeys-desktop and journeys-mobile, including "fast taps leave the Log and Done buttons clickable"). Red on old code: with the 5 app files reverted to origin/main, both projects fail with `Expected: 0 Received: 4` snackbars. Manual check on the dev server (:3142, `FEATURE_BITE_MODE=on`, qa-angler, QA Private Honey Hole) with harder taps than the journey uses (3 species buttons clicked back to back with `noWaitAfter`, then Other): Pixel 7 and 1280px both show 4 catches logged, 0 `#flash .m3-snackbar`, 1 last-action line, and a trial click passes on Log and on Done. Screenshots: /tmp/qa-s2f042/bite-mobile-line.png (the line sits in the page flow under Undo), /tmp/qa-s2f042/bite-mobile.png. QA's catches were undone afterwards. |
| 2 | Turbo stream: one `replace bite_tally` with "Logged X.", no flash stream; a second log replaces the line; a double tap logs once and shows no line | pass | `spec/requests/bite_mode_spec.rb` "answers with a turbo stream that replaces the tally", "a second log replaces the confirmation line instead of adding one", "a repeat tap within 3 seconds logs one catch". QA added in `bite_mode_qa_spec.rb` "the in-tally confirmation (S2F-042)": "puts the line after the summary with no live region of its own, and no coordinates" (red on old code) and "answers a double tap with the tally only: no line and no snackbar" (regression guard). |
| 3 | Undo answers with "Removed the last catch." in the tally and no flash stream; an empty undo shows no line | pass | `bite_mode_spec.rb` "undo deletes the newest session catch only" and "undo with an empty session deletes nothing"; the "log three fish ... undo one" journey asserts the line in `#bite_tally` (desktop and mobile green). Seen manually: "Removed the last catch." in the tally with 0 snackbars. |
| 4 | HTML and iOS redirect with no notice; the reloaded page shows the change | pass | `bite_mode_spec.rb` HTML and iOS redirect examples for create and undo (`flash[:notice]` nil, follow_redirect shows no `.m3-snackbar` and the tally count). QA added "shows the iOS app the undone tally on the reloaded page with no line and no snackbar" (red on old code). |
| 5 | Refusals unchanged: 404s and the turbo-stream "Record not found" alert | pass | Refusals block in `bite_mode_spec.rb` plus "a turbo-stream 404 still shows the Record not found alert snackbar". Flag stubbed off still returns 404 (`flag_off!` examples). QA added "still refuses a suspended poster through the #flash alert, with no line and no catch" (regression guard: `block_suspended_poster` still interrupts via `#flash` with role=alert). |
| 6 | Post-deploy gate and Sentry watch | n/a until release | Release-watcher: `bin/post-deploy-check` and `bin/release-watch watch <sha>`. |

Other checks:
- Flag: `bite_mode` stubbed off returns 404 on show, create and undo (existing refusals plus the QA bait examples). The card adds no flag, so old behaviour behind a flag does not apply.
- Unhappy paths: signed out redirects to sign-in, another angler's spot returns 404, a missing or unknown species returns 404, a suspended poster gets the alert, and species names with HTML are escaped in the line (existing QA escape example checks the whole body). Spot coordinates are absent from the create stream (QA example).
- SPEC_CLOCK: `bite_mode_spec.rb` + `bite_mode_qa_spec.rb` give 73 examples, 0 failures at each of utc-midnight, month-end, year-end and leap-day. Dated records are created under `travel_to`.
- Tests worth the tick: CI gate, Tests accompany code and Changed JS lines are all success on ca16033. Mutation: no file in `config/mutation.yml` touched. I mentally broke each criterion (put `flash.now` back, dropped `last_action:`, set a notice on the redirect, used `raw` on the line): each one is caught by a named example.
- Ran: `bin/verify --fast` (pass) and `bin/spec-for --no-system` (2151 examples, 0 failures). Full `bin/spec-for` here hit a local ChromeDriver/Chrome version mismatch in `spec/system/catches_spec.rb` (the browser never started). That is an environment problem: CI `RSpec (system)` is green on ca16033, and CI gate on 064ba0a re-runs it. Full `bin/verify` not run, per policy.
- Observation, not a finding: on Pixel 7 the fixed "Mark Spot" FAB sits level with "Done" at the bottom of the bite page. They do not overlap (trial click on Done passes) and this predates the card.

Verdict: pass

## Risk
History: none (first round).

Verdict: auto_merge
- Head 064ba0ad04e89ae071e6cd25bf4d4cdb622b7976. Tier low, 6 structural points (size only: 11 files, 284 lines). No hard stops, no schema, no ios/.
- Changed-line coverage 100.0% (3/3); tier needs 80%.
- Specs: cloud session, so `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 4693 examples, 0 failures, 63 pending. System specs rely on CI gate.
- CI gate on head: completed success (no failed or cancelled checks).
- Sanity check: no raise. Controller change only drops the notice and sets @last_action (ERB-escaped); no coordinates rendered; test-only backdoor command is behind the E2E guard.
- Gaps: none.

## Visual
History: 2026-12-16 round 1 (main 021085e vs head 064ba0a): pass.

Setup: own worktree on scratch DB `spot2fish_visual_s2f-042` (seeded), port 3251 for both runs, `FEATURE_BITE_MODE=on`, Playwright 1.65.2 on the 1243 Chromium build. Dev-login angler (first non-admin user) at their own spot 6 ("expedita").

Covered: `playwright.visual.config.ts` default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`) plus `VISUAL_PATHS=/catches/bite?spot_id=6`, on desktop (Desktop Chrome 1280x720) and mobile (Pixel 7). Plus a scripted tap pass on the bite page, on main and on the branch, at desktop and Pixel 7 in light and dark (`colorScheme`, `html[data-theme]` confirmed): three different species buttons (waiting for each tally update), then "Other species" -> Bluefish -> Log, screenshots right after (within the 5 s snackbar life), then "Undo last".

Static comparison: 22/22 identical to main in both runs (no diff images; the bite page at rest shows no line, as expected). No noise.

Tap pass (the card's change):
| | main | branch |
|---|---|---|
| `#flash .m3-snackbar` after 4 logs | 4 (5 after undo) | 0 (0 after undo) |
| in-tally line | none | "Logged Bluefish.", then "Removed the last catch." |
| trial click Log / Done | desktop: Log blocked; Pixel 7: Done blocked | ok / ok in all 4 runs |
| horizontal scroll | no | no |

- intended: snackbar stack gone, one line under Undo last inside the tally card (criterion 1: "no snackbar is shown on the bite page, the tally card shows 'Logged <that species>.' as one line under the tally, and the Other-species 'Log' button and 'Done' can be clicked straight away"; criterion 3 for the undo line). Main: four dark snackbars cover Log's lower edge down to the bottom nav on Pixel 7. Branch: line sits in flow, full row, `on-surface-variant` body-medium, readable in light and dark, does not crowd Undo; tally card height grows by one line and pushes the buttons down ~30 px, no overlap anywhere.
- breakage: none.
- noise: none in the comparison. (Phone full-page captures repeat the fixed app bar/bottom nav mid-image: a Playwright full-page stitching artefact of fixed elements, same on main; judged from viewport shots.)
- Observation, not from this card: on Pixel 7 the fixed "Mark Spot" FAB floats over the left of the Species select / Done row depending on scroll, same on main (QA noted it too).

Screenshots (local, not kept after the session): /tmp/s2f042-visual-shots/{main,branch}-{desktop,phone}-{light,dark}-{0-before,1-after-taps-viewport,2-after-taps-top,2-after-taps-full,3-after-undo-viewport}.png (main has no `-top` shot). Kept: /mnt/project-files/tech-debt-2026-12-16/S2F-042/visual-phone-after-taps.png, /mnt/project-files/tech-debt-2026-12-16/S2F-042/visual-desktop-after-taps.png.

Cleanup: scratch DB dropped, worktree removed.

Verdict: pass

## Privacy
privacy-auditor, 2026-12-16, PR 308 064ba0a vs 021085e: 0 findings. No coordinates, no new surface, set_spot owner-scoped, last_action escaped (fixed strings + catalog fish name), catches stay private; e2e bite_history backdoor behind the E2E boot guard and scoped with user.spots.find. Note: keep last_action escaped if it ever carries user text.

## Release
- 2026-12-16 releaser: merged PR 308 (squash, pinned to head 064ba0a), merge commit d265ebd2b61318bee975967c9f495d8ec5f56ecf. Previous release v181 (021085eb). Release-watcher next.
- 2026-12-16 release-watcher: Heroku v182 released d265ebd2 (created 03:35:54Z, previous v181 021085eb). Post-deploy gate run 49711388159 (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49711388159): success. Sentry watch 30 min (16 checks): healthy, no regression. monitor.yml latest run (2026-12-14) green and before the release. Nothing undone.
- Final Status: released
