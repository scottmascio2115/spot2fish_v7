---
id: S2F-042
title: Bite mode, quick taps no longer stack snackbars over the Log and Done buttons
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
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
