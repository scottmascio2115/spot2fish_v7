---
id: S2F-039
title: Bite mode, a big-button screen that logs a catch with one tap at the water
status: released          # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-019             # the work/ideas.md entry this came from
branch: card/S2F-039-bite-mode-screen
depends_on: []
touches_schema: false
ios: false
flag: bite_mode
hard_stop: [gate_integrity]   # Judge: docs/feature_flags.yml is a gate_integrity path in script/agent_loop/risk_score.rb; the new flag entry needs Scott's OK (recommend approve)
overlaps: [S2F-040]     # config/routes.rb, app/controllers/bite_mode_controller.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, test]
attempts: { review: 0, qa: 1, tests: 0, conflicts: 0, refine: 1 }
risk: hard_stop/high
pr: 293
---

## Why
When the fish are biting, the full catch form (spot select, species combobox, time
field, expander) is too many taps per fish with wet, cold hands, so anglers log the
first fish and give up on the rest (I-019, strategy theme 2: "fewer taps to log a
catch ... works one-handed, with wet hands"). Bite mode: pick the spot once, then
one tap per fish.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. The owner of a spot sees a "Bite mode" button on that spot's page; a member viewing someone else's public spot does not, and nobody sees it while the `bite_mode` flag is off for them.
   Verify: e2e: `e2e/journeys.spec.ts` "bite mode: log three fish in three taps, undo one, the logbook keeps them private" (button present for owner) · integration: `spec/requests/bite_mode_spec.rb` "spot page shows the Bite mode button only to the owner" and "hides the button when bite_mode is off"
2. `GET /catches/bite?spot_id=<own spot>` shows the spot's name, up to three full-width species buttons plus an "Other" species picker, and the session tally "No fish yet this session". The three species are ordered by the angler's own catch count at that spot, then by the angler's catch count anywhere, then filled from the fallback list (Largemouth Bass, Bluegill, Black Crappie, Walleye, Smallmouth Bass) skipping species already chosen; ties break by species name.
   Verify: e2e: same journey · integration: `spec/requests/bite_mode_spec.rb` "renders the species buttons for an own spot" · unit: `spec/services/bite_mode_species_spec.rb` "orders by count at the spot, then overall, then the fallback list" and "breaks ties by name" and "a new angler gets the first three fallback species"
3. Tapping a species button, or choosing any catalog species under "Other", logs one catch for the current user at that spot with that species, `caught_at` = now, `public` = false, and `bait_used` = the bait on the angler's most recent catch (by `caught_at`) at that spot that had a bait (blank if none); the page stays on bite mode and the tally updates without a reload, e.g. "2 Largemouth Bass, 1 Bluegill this session". The logged catches appear in the owner's logbook as private and nowhere in the feed or on other anglers' views.
   Verify: e2e: same journey (three taps, tally text; logbook shows them, a second angler's feed does not) · integration: `spec/requests/bite_mode_spec.rb` "POST logs a private catch with now, the species and the last bait at the spot", "answers with a turbo stream that replaces the tally", "Other logs the chosen species" and "logged catches are private" · unit: `spec/services/bite_mode_session_spec.rb` "last_bait picks the newest catch at the spot with a bait"
4. "Undo last" deletes only the newest catch logged at this spot since the bite page was opened, and the tally drops by one; with nothing to undo it changes nothing. A double tap logs one catch: the button is disabled while the request is in flight, and the server ignores a second bite-mode log for the same user, spot and species within 3 seconds (it answers 200 with the unchanged tally).
   Verify: e2e: same journey (undo, tally drops) · integration: `spec/requests/bite_mode_spec.rb` "undo deletes the newest session catch only", "undo with an empty session deletes nothing" and "a repeat tap within 3 seconds logs one catch" · unit: `spec/services/bite_mode_session_spec.rb` "tally counts only the user's catches at the spot since the session start" and "duplicate? is true within 3 seconds for the same spot and species, false after or for another species"
5. Refusals: a `spot_id` the user does not own (someone else's public or private spot, or a missing id) answers 404 on GET, POST and undo and writes nothing; a signed-out visitor is sent to sign-in; a user who has not accepted the terms is sent to the terms page; a posting-suspended user gets the suspension alert and no catch; with the flag off every bite route answers 404.
   Verify: integration: `spec/requests/bite_mode_spec.rb` "refuses another angler's spot (public and private) with 404 and no catch", "redirects a signed-out visitor to sign in", "sends a user without terms to the EULA page", "refuses a suspended poster", "404s every route when bite_mode is off"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- New `BiteModeController` (inherits `ApplicationController`; keep `authenticate_user!` and `ensure_eula!`, skip nothing). Routes as collection routes inside `resources :catches`: `GET /catches/bite` -> `bite_mode#show`, `POST /catches/bite` -> `bite_mode#create`, `DELETE /catches/bite/last` -> `bite_mode#undo`. Collection routes so `bite` never resolves as a catch id.
- A `before_action` returns 404 (`raise ActiveRecord::RecordNotFound`) unless `FeatureFlag.enabled?(:bite_mode, current_user)`. Another `before_action` loads the spot with `current_user.spots.find(params[:spot_id])` (404 for anything not owned; same rule as `catch_params`, never a looser lookup). `block_suspended_poster` runs before `create`.
- The bite controller does not use `catch_params`. It builds `current_user.catches.build(spot: @spot, fish: Fish.find(params[:fish_id]), caught_at: Time.current, public: false, bait_used: <last bait>)`; the client never sends `caught_at`, `bait_used`, `public` or `spot_id` other than the loaded own spot.
- Session = catches by the current user at this spot with `created_at >= since`, where `since` is epoch seconds set by `show` to now and carried as a hidden field / query param (`since`) on every bite form. The server clamps it: missing, unparseable, in the future or older than 24 hours becomes now (show) / 24 hours ago (create, undo). No session table, no migration.
- Rules live in two plain-Ruby services: `BiteModeSpecies.for(user, spot, limit: 3)` (criterion 3; at most 2 grouped count queries + 1 Fish lookup) and `BiteModeSession.new(user, spot, since)` with `tally` (one grouped count query, returns `[[fish_name, count], ...]` ordered by count desc then name), `last_bait`, `duplicate?(fish)` and `last_catch`.
- Tally sentence: "<n> <species>" joined by ", ", ending " this session"; zero is "No fish yet this session". No pluralising of species names.
- `create` and `undo` answer `turbo_stream` replacing `#bite_tally` (partial `bite_mode/_tally`) and prepending the flash; HTML fallback (and the Turbo Native app) redirects back to `bite_catches_path(spot_id:, since:)` with the notice "Logged <species>." / "Removed the last catch.".
- Buttons: `button_to` forms with `class: 'm3-btn m3-btn--filled'` full width, minimum 72px tall (`components/_bite_mode.scss`), one per species; Turbo already disables the submitter while in flight, and add `data: { turbo_submits_with: 'Logging…' }`. "Other" is a `<details>` with a species `<select>` (Fish.ordered) and a filled "Log" button. "Undo last" is `m3-btn--outlined`, shown only when the tally is non-zero. A "Done" text button links to `catches_path`.
- Entry point: one "Bite mode" `m3-btn--tonal` link in the owner-only header block of `spots/show.html.erb`. The Mark Spot (quick) flow already lands on this page, so that flow gets the button too; no separate flash link.
- The page shows the spot by `name` only: no coordinates, no map.
- Flag entry in `docs/feature_flags.yml`: `bite_mode`, class `ui`, added = merge date, code globs `app/controllers/bite_mode_controller.rb`, `app/services/bite_mode_*.rb`, `app/views/bite_mode/**`, metric line exactly "/admin Bite mode panel (bite-mode share, Catches per angler who logged), S2F-040". This is the final metric line: S2F-040 does not edit `docs/feature_flags.yml`. Starts off in production (`FEATURE_BITE_MODE` unset). The existing `spec/agent_loop/flag_registry_spec.rb` enforces the entry; nothing else in that file changes.
- `docs/app_map.yml`: add the controller, services, views and SCSS to the `catches` feature (code + specs), the route to `routes`, and mention bite mode in its summary.
- `e2e/route_coverage.yml`: `bite_mode#show` with `ci: [e2e/journeys.spec.ts]` only (the journey writes catches; the flag is off in production so the production smoke must not open it); the existing `spec/routing/e2e_route_coverage_spec.rb` enforces the listing).
- Judge: a separate `BiteModeController` that builds the catch itself (instead of posting to `catches#create` as I-019 proposed) is accepted: it leaves the normal form and `catch_params` untouched and its spot lookup (`current_user.spots.find`, co-owners included, same as `catch_params`) is stricter, not looser.
- Judge: "Undo last" may remove a catch the same angler logged at this spot from the normal form in another tab during the session window; accepted for slice 1 (own catch, own spot, the tally shows what will go). No change needed.
- Judge: `docs/feature_flags.yml` is a `gate_integrity` path (`script/agent_loop/risk_score.rb`), so this card carries `hard_stop: [gate_integrity]` for the one new registry entry; nothing else in that file changes. Recommendation to Scott: approve (class `ui`, starts off).
- Judge: measurability guardrail (work/strategy.md): the flag-rollout run must not advance `bite_mode` past `admins` until S2F-040 is released, so the 4-week review has a number to read.

- Judge: the metric line uses S2F-040's panel label "Catches per angler who logged" (all catches / distinct anglers with a catch), not "catches per active angler": strategy's active angler also counts saved spots, so the registry must name what the panel actually shows.

## Out of scope
- "Finish session" (slice 2 of I-019: add length, photo or public toggle to the session's catches in one place). DEFERRED to a later idea once usage is known.
- Admin count of bite-mode catches (S2F-040).
- Native iOS work (a native button or widget); the web page works inside the Hotwire Native shell as-is.
- Changing `catches#create`, `catch_params` or the normal catch form.
- Offline logging.

## Notes for the developer
- Files: `config/routes.rb`, new `app/controllers/bite_mode_controller.rb`, `app/services/bite_mode_species.rb`, `app/services/bite_mode_session.rb`, `app/views/bite_mode/{show.html.erb,_tally.html.erb,create.turbo_stream.erb,undo.turbo_stream.erb}`, `app/views/spots/show.html.erb`, `app/assets/stylesheets/components/_bite_mode.scss` (import it), `docs/feature_flags.yml`, `docs/app_map.yml`, `e2e/route_coverage.yml`, `e2e/journeys.spec.ts`, specs named above.
- Invariants: spot privacy (own spots only, `current_user.spots.find`; never render coordinates); `ensure_eula!` stays on; N+1 (prosopite raises in test: the tally and species list are grouped queries, never per-fish loops); catches stay private (`public: false` set server-side).
- `Catch` saves re-run `TrophyAwarder` (after_save/after_destroy); a private catch cannot hold a trophy, so this is cheap but expect those queries in the request.
- In test an unset flag counts as on; stub `FeatureFlag.enabled?` for the off cases. Check how `bin/e2e` sets flags so the journey runs with it on.
- Duplicate guard: compare against `current_user.catches.where(spot:, fish:).where('created_at > ?', 3.seconds.ago)`; no lock or unique index (Undo is the backstop).

## Log
- 2026-12-14 refiner: created
- 2026-12-14 judge: revise (round 1). Fixes: (1) 10 criteria, cap is 6: merge 2+3 (screen and species order), 4+5+9 (tap or Other logs a private catch with now and last bait, updates the tally, never in the feed), 6+7 (undo and double-tap guard); move 10 into Design decisions (the existing flag_registry and route_coverage specs already enforce it); keep every Verify name. (2) Write the final `bite_mode` metric line in `docs/feature_flags.yml` here ("/admin Bite mode panel (bite-mode share, catches per active angler), S2F-040") so S2F-040 does not touch the gate file. Judge set hard_stop: [gate_integrity] for the registry entry.
- 2026-12-14 refiner: revised (round 1): merged criteria 2+3, 4+5+9, 6+7 (now 5 criteria, every Verify name kept); moved the flag-registry and route-coverage listing into Design decisions; wrote the final `bite_mode` metric line so S2F-040 does not touch `docs/feature_flags.yml`. hard_stop unchanged.
- 2026-12-14 judge: approve (gate 1, round 2). 5 observable criteria with spec paths, no migration, overlaps [S2F-040], flag bite_mode, hard_stop [gate_integrity] for the one docs/feature_flags.yml entry (Scott's OK needed; recommend approve). Judge fixed the metric label to "Catches per angler who logged" to match S2F-040.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/293 (branch `card/S2F-039-bite-mode-screen`, head a43b92e)
- bin/verify: not run as one command (cloud session). Run by hand on 2026-12-14, all passed: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (4598 examples, 0 failures, 63 pending), `bin/rubocop` (729 files, no offenses), `bin/lint` (erb_lint, ESLint, tsc, migration guard), `bundle exec brakeman` (no warnings), `yarn test` (293 passed), `bin/app-map --check`, `bin/tests-accompany-code --base origin/main` (ok), `bin/changed-lines-coverage --only ruby --base origin/main` (93/93 lines, 16/16 branch arms). System specs not run here; `CI gate` is the proof for them.
- bin/e2e: Playwright did run here (PLAYWRIGHT_BROWSERS_PATH pointed at /opt/pw-browsers, with build 1243 symlinked as 1255). `bin/e2e e2e/journeys.spec.ts -g "bite mode"`: 2 passed (journeys-desktop, journeys-mobile).
- SPEC_CLOCK: the new specs and the privacy sweep were green at utc-midnight, month-end, year-end and leap-day (148 examples each).
- Red first (commit 1df1f97, tests only):
  - `bin/rspec spec/services/bite_mode_species_spec.rb`: `NameError: uninitialized constant BiteModeSpecies`
  - `bin/rspec spec/services/bite_mode_session_spec.rb`: `NameError: uninitialized constant BiteModeSession`
  - `bin/rspec spec/requests/bite_mode_spec.rb`: 25 examples, 24 failures. The route examples failed with `undefined local variable or method 'bite_catches_path'` / `'bite_last_catches_path'`, and "spot page shows the Bite mode button only to the owner" failed with `expected "<!DOCTYPE html>..." to include "Bite mode"`. The flag-off "hides the button" example passed before the code existed, as it should: it proves the old page is unchanged.
  - `bin/e2e --no-build e2e/journeys.spec.ts -g "bite mode" --project journeys-desktop`: timed out at `getByRole('link', { name: /bite mode/i }).click()` (journeys.spec.ts:1009)
- Files: `app/controllers/bite_mode_controller.rb`, `app/services/bite_mode_species.rb`, `app/services/bite_mode_session.rb`, `app/views/bite_mode/{show.html.erb,_tally.html.erb,create.turbo_stream.erb,undo.turbo_stream.erb}`, `app/views/spots/show.html.erb`, `app/assets/stylesheets/components/_bite_mode.scss` (+ import in `application.scss`), `config/routes.rb`, `docs/feature_flags.yml` (the one `bite_mode` entry), `docs/app_map.yml`, `e2e/route_coverage.yml`, `e2e/journeys.spec.ts`, `spec/requests/bite_mode_spec.rb`, `spec/services/bite_mode_species_spec.rb`, `spec/services/bite_mode_session_spec.rb`, `spec/routing/location_privacy_sweep_spec.rb` (that sweep fails when a new GET route is missing, so the new page is added there, as a stranger, for three spot visibilities).
- For the reviewer:
  1. 404s: the app-wide `record_not_found` redirects HTML to /spots with a 302. Criterion 5 asks for a 404, so `BiteModeController` has its own `rescue_from` that renders `errors/not_found` with status 404 (HTML), or the flash plus a 404 (turbo stream). This covers the flag check, the `current_user.spots.find`, and an unknown `fish_id`.
  2. The duplicate tap answers 200 with the tally stream and no flash. Undo with nothing to undo answers 200 with an unchanged tally and no flash. HTML and the Turbo Native app get a 303 back to `bite_catches_path(spot_id:, since:)`.
  3. `BiteModeSession.since` clamps `since`. It accepts an integer epoch between 24 hours ago and now. Anything else (including partly numeric values like "12abc") becomes now in `show`, or 24 hours ago in create and undo.
  4. `duplicate?` and `last_bait` look at all of the angler's catches at the spot, not only the session's. That follows the card's note and criterion 3.
  5. Spot page: the Edit link and the new Bite mode link now sit in a `.m3-spot-owner-actions` wrapper, so they wrap on a phone.
  6. `config/mutation.yml` was not touched. The ownership rule is one line, `current_user.spots.find`, and the request spec covers it. If the loop wants `BiteModeController` as a mutation subject, that also means editing `.github/workflows/mutation.yml` `paths:`, which is outside this card's file list.
  7. Review request: the call to request Scott's review returned 422 ("cannot be requested from pull request author"). The assignee is set.
- 2026-12-14 07:14Z Scott approved the gate_integrity stop (new bite_mode registry entry) on his decision card: merge once all other checks pass.

- QA round 1 fixes (2026-12-14, head b2a2223):
  1. Criterion 2 tie-break (QA `spec/requests/bite_mode_qa_spec.rb:134`): fixed. `BiteModeSpecies` now sorts the at-spot tier by `[-count at spot, -count anywhere, name]`, so a tie at the spot is broken by the angler's count anywhere and only then by name. The overall and fallback tiers are unchanged, and it still runs 2 grouped counts + 1 Fish lookup. Red first (d46c542, test only): `bin/rspec --require rails_helper spec/services/bite_mode_species_spec.rb` "breaks a tie at the spot by the count anywhere, then by name": `expected: ["Yarrow Tie", "Alder Tie", "Birch Tie"] got: ["Alder Tie", "Birch Tie", "Yarrow Tie"]`; the QA example printed `expected: ["Zulu Tie", "Alpha Tie"] got: ["Alpha Tie", "Zulu Tie"]`. The fix is in b2a2223, and both are green now. The PR body (criterion 2) names both tests.
  - Stages run by hand on b2a2223 (cloud session): `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` 4610 examples, 0 failures, 63 pending; `bin/rubocop` 730 files, no offenses; `bin/lint` ok; `bundle exec brakeman` 0 warnings; `yarn test` 293 passed; `bin/app-map --check` ok; `bin/tests-accompany-code --base origin/main` ok; `bin/changed-lines-coverage --only ruby --base origin/main` 94/94 lines, 16/16 arms. Bite specs (58 examples) are green at SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. I did not rerun system specs or Playwright, because this change only touches the service's sort key; `CI gate` on b2a2223 is the proof for those.

## Review
- History: round 1 (head a43b92e): approve, 0 findings. Round 2 (head b2a2223): approve, 0 findings (below).

### Round 2 (head b2a2223)
- Delta reviewed in full: `git diff a43b92e55dcaa3a2d88612e1f3841440efb05bf2 b2a22239324011dc58d01328b0d6165fab43ea30` (395310a QA test-only, d46c542 test, b2a2223 fix). Overall: merge-base with main is still b430e08 (= origin/main), so the full diff is the round-1 diff plus this delta. `CI gate` on b2a2223: completed, success.

Verdict: approve

Findings: none blocking.

Checked:
- `app/services/bite_mode_species.rb`: the at-spot tier now sorts by `[-count at spot, -count anywhere, name]`; the overall tier passes no tie-break (`{}` default) and is unchanged; still 2 grouped counts + 1 Fish lookup. Matches criterion 2 and closes the QA finding. Header comment updated truthfully.
- Test-first: d46c542 (unit spec only) precedes b2a2223; the new example yields [Alder, Birch, Yarrow] under the old sort, so it fails without the fix. The QA example at `spec/requests/bite_mode_qa_spec.rb:134` also went red-then-green. `Red first:` lines for both are in `## Dev`. Existing "breaks ties by name" example is unchanged and still meaningful (equal counts everywhere).
- `spec/requests/bite_mode_qa_spec.rb` (QA): adds co-owner, undo scope, 3 s boundary, missing `fish_id`, escaping and `:app` variant checks; nothing deleted, skipped or loosened. Listed in `docs/app_map.yml` under the feature's specs.
- No route, controller, view, flag, CI, mutation-config or coverage-skip changes in the delta; nothing outside the card.

Review-only principles: 1 ok · 2 n/a · 3 n/a (no disables) · 4 n/a · 5 n/a (no form/handler change) · 6 n/a · 7 n/a · 8 n/a · 9 ok (both new tie-break tests fail on a43b92e; no stub of the service) · 10 n/a (own catches only) · 11 n/a (no UI change) · 12 ok

### Round 1 (head a43b92e)
- Diff reviewed: `git diff b430e08be0519f1d24594745f68b4a09b1a1ca7a a43b92e55dcaa3a2d88612e1f3841440efb05bf2` (merge-base = main b430e08, head a43b92e). `CI gate` on a43b92e: completed, success.

Verdict: approve

Findings: none blocking.

Checked:
- Criteria 1-5 each implemented and covered: request spec (`spec/requests/bite_mode_spec.rb`) for owner/non-owner/flag-off button, GET render and species order, POST attributes (now, private, last bait, client-sent `caught_at`/`bait_used`/`public` ignored), turbo-stream tally, Other, double tap within 3 s, undo newest only / empty undo, and every refusal (other's public and private spot, missing id, signed out, no terms, suspended poster, flag off) on GET, POST and DELETE. Unit specs for `BiteModeSpecies` (order, ties, fallback, query count) and `BiteModeSession` (tally, summary, last_bait, duplicate?, last_catch, since clamp). Playwright journey in `e2e/journeys.spec.ts` runs desktop and Pixel 7.
- Test-first: 1df1f97 holds only the four spec files; a43b92e adds the code. `Red first:` lines present in `## Dev`.
- Authorization: `authenticate_user!` and `ensure_eula!` inherited, nothing skipped; flag check raises 404 before the spot lookup; `current_user.spots.find(params[:spot_id])`; `block_suspended_poster` on create; catch built server-side, no `catch_params`, no mass assignment.
- Spot privacy: page renders `@spot.name` only; URLs carry `spot_id` only; the privacy sweep now covers `bite_mode#show` as a stranger for three visibilities.
- N+1: species = 2 grouped counts + 1 Fish lookup; tally = 1 grouped count.
- `docs/feature_flags.yml`: the diff is only the one `bite_mode` entry (class `ui`, card's globs and exact metric line). Scott approved the gate_integrity stop at 07:14Z.
- `docs/app_map.yml` (catches feature: code, specs, routes, summary, notes) and `e2e/route_coverage.yml` (`bite_mode#show`, ci journeys only) updated as the card says. No `.github/`, `script/ci/`, `bin/ci-*`, mutation config or coverage-skip changes. Nothing outside the card's file list except `spec/routing/location_privacy_sweep_spec.rb`, which adds coverage and loosens nothing.

Optional:
- `app/controllers/bite_mode_controller.rb:82` the HTML 404 renders `errors/not_found`, whose copy points at public spots; a signed-in angler gets that copy inside the app layout. Fine for a flag-gated page.
- `docs/feature_flags.yml` `bite_mode.code` does not list `app/views/spots/show.html.erb`, which also reads the flag (the card fixed the globs, so leave as is).

Review-only principles: 1 ok · 2 n/a · 3 n/a (no disables) · 4 n/a · 5 ok (forms not in a turbo-frame; the new `rescue_from` answers turbo stream with 404) · 6 n/a · 7 n/a · 8 n/a · 9 ok (flag-off button test passes before the change by design, but fails if the flag check is dropped) · 10 ok (own catches at own spots only; no new view of others' content) · 11 ok (single-column layout; journey runs on the Pixel 7 project; no system spec added) · 12 ok

## QA
- History: round 1 (2026-12-14, head a43b92e -> QA test commit 395310a): fail (criterion 2: a tie at the spot ignored the count anywhere). Round 2 (head b2a2223 -> QA test commit e0d8c01): pass.
- Worktree /home/user/wt/S2F-039, branch head e0d8c01 (I pushed one more test-only commit: `spec/requests/bite_mode_qa_spec.rb` "ranks by the count at the spot before the count anywhere"; re-score risk on the new head). Only change since round 1 is `app/services/bite_mode_species.rb` (sort key) + its unit spec, so round-1 evidence for 1, 3, 4, 5 carries; their specs were re-run green on the new head.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Bite mode button: owner only, hidden with flag off | pass | `bite_mode_spec.rb` "shows the Bite mode button only to the owner", "hides the button when bite_mode is off"; QA co-owner example; journey passes desktop + Pixel 7 on b2a2223; round-1 screenshot /tmp/qa-s2f039/journeys-mobile-spot.png (view unchanged) |
| 2 | Bite page: name, up to 3 species ordered by count at spot, then count anywhere, then fallback; ties by name | pass | Round-1 finding fixed: QA `bite_mode_qa_spec.rb` "breaks a tie at the spot by the count anywhere before the name" and dev `bite_mode_species_spec.rb` "breaks a tie at the spot by the count anywhere, then by name" green. New QA example "ranks by the count at the spot before the count anywhere" (2 at spot vs 1 at spot + 5 elsewhere, read from the rendered buttons) kills the swapped-key mutant `[-tie_break, -counts, name]`, which survived every other example (verified by applying it locally: 1 failure, reverted). Name tie, fallback fill/skip, new angler, limit, <=3 queries examples green. Rest of the screen unchanged since round 1 (/tmp/qa-s2f039/journeys-mobile-bite-empty.png) |
| 3 | Tap / Other logs private catch, now, last bait; tally updates in place; not in feed | pass | `bite_mode_spec.rb` POST examples, `bite_mode_session_spec.rb` last_bait, QA co-owner bait/tally/escaping/`:app` examples; journey (feed, profile, second angler) green on b2a2223 |
| 4 | Undo newest session catch only; double tap logs one | pass | `bite_mode_spec.rb` undo/double-tap examples; QA undo-scope and exact-3 s boundary examples; journey undo step green |
| 5 | Refusals (404 not owned/missing, sign-in, EULA, suspended, flag off) | pass | `bite_mode_spec.rb` refusals block (GET/POST/DELETE); QA missing `fish_id` 404 |

- Clock: the four bite spec files (59 examples) green with no SPEC_CLOCK and at utc-midnight, month-end, year-end, leap-day.
- Test value: tests-accompany-code ok; changed-lines coverage 94/94 lines, 16/16 arms; no `config/mutation.yml` subject touched.
- Gate by hand (cloud session; system specs not run, `CI gate` on b2a2223 is their proof): app-map --check ok; rubocop 730 files no offenses; bin/lint ok; brakeman 0 warnings; yarn test 293 passed; rspec non-system 4611 examples, 0 failures, 63 pending; `bin/e2e e2e/journeys.spec.ts -g "bite mode"` 2 passed (desktop, mobile).
- Note (carried): the e2e catalog only seeds Largemouth Bass, so the three-button layout is proven by request/unit specs only.

Verdict: pass

## Risk
Verdict: hard_stop (the only stop is the gate_integrity one below, approved by Scott 2026-12-14 07:14Z, logged in Log and work/decisions.md; nothing else stands between this card and release)
Head: e0d8c016987ace5c44e000954d4900a63821ae28. History: first scoring round.
- Tier: high. Structural points 45 (+20 spot_privacy app/views/spots/show.html.erb, +5 routes config/routes.rb, +20 size: 20 files, 1170 lines).
- Changed-line coverage: 100.0% (94/94); tier needs 95%. Met.
- Specs: `bin/rspec` without system specs (cloud session, no Chrome): 4611 examples, 0 failures, 63 pending (all Azurite not reachable, environmental).
- CI gate on head: completed / success (all 30 check runs green, including RSpec (system), Playwright e2e, Rollback/upgrade-path, Brakeman).
- Hard stop: gate_integrity, docs/feature_flags.yml (new flag entry). Approved by Scott for this card.
- Sanity check: spots/show change is an owner-only link; bite mode views render no coordinates; `bite_mode#show` is in spec/routing/location_privacy_sweep_spec.rb for private, honey-hole and shared spots. No gaps.
Gaps: none (0).

## Visual
- History: round 1 (2026-12-14, head e0d8c01): pass.
- Setup: scratch dev DB `spot2fish_visual_s2f-039` (seeded on main, then migrated on the branch: no migration in this card), port 3041, worktree /home/user/wt/S2F-039-visual (removed). The dev login signs in user 1, who owns spot 6 ("expedita"); spot 31 is another angler's public spot.
- Pages: the default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`), plus `/spots/6` (own spot), `/spots/31` (another angler's public spot) and `/catches/bite?spot_id=6` (new page, flag on only). Viewports: desktop (Desktop Chrome 1280x720) and mobile (Pixel 7, 412 wide). There were extra ad-hoc captures at 360x780, 412x915 and 1280x720: the spot pages, the bite page after two taps (tally + Undo), "Other species" open, and dark mode.
- Baseline: origin/main b430e08, 24 shots. Runs: branch with the flag off x2, then with `FEATURE_BITE_MODE=on` x2.
- Flag off (run 1: 24/24 identical; run 2: 23/24): every page matches main, including `/spots/6` and `/spots/31`. The only diff is mobile `/profiles` in run 2.
  - noise: mobile `/profiles` (run 2 flag off, run 2 flag on). Identical cards in a different order. `AnglerRanker` reseeds from `current_sign_in_at` on every dev login, the card doesn't touch profiles, and the other run matched exactly. /tmp/s2f039-visual/results-off2/visual-angler-angler-profiles-mobile/profiles-{expected,actual,diff}.png
- Flag on:
  - intended: mobile `/spots/6` (both runs, 412x931 -> 412x979). A tonal "Bite mode" button with the phishing icon now sits above the outlined Edit button in `.m3-spot-owner-actions`. Matches criterion 1: "The owner of a spot sees a 'Bite mode' button on that spot's page". /tmp/s2f039-visual/results-on1/visual-angler-angler-spots-6-mobile/spots-6-{expected,actual,diff}.png
  - intended: desktop `/spots/6`. "Bite mode" sits beside Edit, right-aligned on one row. This stayed under the 1% diff threshold, so the check passed; checked by eye in /tmp/s2f039-visual/extra/desktop-spot6-top.png
  - unchanged: `/spots/31` (non-owner) in both viewports and both runs; the ad-hoc run counted 0 Bite mode links at all three widths (criterion 1, the non-owner half).
  - new page: `/catches/bite?spot_id=6` (no main baseline; run 1 wrote it, and run 2 matched it, so it renders the same each time). Shows the "BITE MODE" eyebrow, the spot name only (no coordinates, no map), the tally "No fish yet this session", three filled full-width species buttons (72px tall at every width), an "Other species" text button and a "Done" text button. After two taps: "1 Cobia, 1 Lingcod this session" plus an outlined "Undo last". With Other open: "Species" label, a select and a filled "Log". Dark mode is legible. No horizontal scroll at 360, 412 or 1280. /tmp/s2f039-visual/results-on1/visual-angler-angler-catches-bite-spot-id-6-{desktop,mobile}/*-actual.png, /tmp/s2f039-visual/extra/{phone360,pixel412,desktop}-bite-{tally,other-open,dark}.png
- Breakage: none. No overlap, clipping, horizontal scroll, lost Material styling or changes on pages the card doesn't touch.
- Polish (not blocking, for a later card if wanted):
  1. Phone `/spots/<own>`: Bite mode and Edit stack, which squeezes "Back to Spots" onto two lines (360 and 412 wide). Nothing overlaps or clips. (/tmp/s2f039-visual/extra/phone360-spot6-top.png)
  2. The bite page leaves no nav item active (`controller_name` is `bite_mode`), so "Catches" isn't highlighted in the desktop app bar.
  3. The bite page shows the raw spot name ("expedita"), but the spot page shows "Expedita".
  4. The tally uses `--md-sys-color-surface-container`, which is #FFFFFF in light mode, so it doesn't stand out from the card.
  5. Rapid taps stack "Logged X." toasts at the bottom of the viewport. They briefly cover the "Other species" select and "Log" button while that picker is open (app-wide flash pattern, transient).
Verdict: pass

## Privacy
privacy-auditor, 2026-12-14, head e0d8c01 vs origin/main b430e08: no findings (0 high / 0 medium / 0 low). Coordinates: bite views render only spot name, id and `since`; Bite mode link sits inside the existing `owned_by?` block behind the flag. Surfaces: BiteModeController skips nothing (auth + EULA on), no sitemap/JSON/public query. Params: `current_user.spots.find` (404 for others) on show/create/undo, flag check first, `block_suspended_poster` on create, catch built server-side with `public: false`, `since` clamped to 24 h. User data: every query scoped to `@user.catches`; undo only destroys own catch at own spot. Tests: location_privacy_sweep covers bite_mode#show; request specs cover other anglers' spots, signed-out, no-terms, suspended, flag-off. Notes (not findings): co-owners can use bite mode on co-owned spots (already see exact coords); page shows the spot name to owner/co-owner only.

## Release
- 2026-12-14 releaser: PR 293 squash-merged, merge commit be0b0a6b61d3beafc9a0b7a5490b1a2a02e28299 (pinned to head e0d8c01). Previous release: v164, commit b430e08be0519f1d24594745f68b4a09b1a1ca7a (rollback target). Hard-stop re-check on the head: only gate_integrity (docs/feature_flags.yml), cleared by Scott 2026-12-14 07:14Z. CI gate success, mergeable, up to date with main. Flag bite_mode starts off in production; do not advance past admins until S2F-040 is released. Release-watcher next.

- 2026-12-14 release-watcher: merge be0b0a6b61d3beafc9a0b7a5490b1a2a02e28299. Heroku v165 (succeeded, live 2026-12-14T08:18:34Z), previous v164 / b430e08. Gate: run 49242973539 (Post-deploy gate be0b0a6b) success. Sentry watch 30 min, 16 checks: healthy. monitor.yml: no run after SINCE, last runs green. Flag bite_mode stays off in production; nothing undone. Status: released
