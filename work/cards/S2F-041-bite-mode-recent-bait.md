---
id: S2F-041
title: Bite mode shows the bait it will save, lets the angler change it, and never copies an old bait
status: released                # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-027             # the work/ideas.md entry this came from
branch: card/S2F-041-bite-mode-recent-bait
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: bite_mode         # the original card's flag; the change is behind it already
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-042, S2F-043]  # judge 2026-12-16: S2F-042 (I-026) edits bite_mode_controller.rb#respond_with_tally, _tally/create/undo views, bite_mode_spec.rb and the bite journey (serial); S2F-043 (I-031) edits the spots journey in e2e/journeys.spec.ts (distant hunk, parallel ok)
fixes_release: S2F-039  # the card whose release this fixes
release_attempt: 1      # I-027 has no "- Release attempt:" line; S2F-039 was not rolled back (v165 released, flag held at admins), so this is the first fix round
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [frontend, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 306
---

## Why
S2F-039 (bite mode, released as v165, flag `bite_mode` at admins) saves every
bite-mode catch with `bait_used` = the newest bait the angler ever logged at that
spot, with no age limit (`BiteModeSession#last_bait`, app/services/bite_mode_session.rb),
and the bite screen never says which bait is being saved. The flag-rollout anglers
review of admins -> pct:25 (2026-12-14 12:55Z, held) found one 45-day-old bait
copied onto all 8 bite-mode catches, shown in the logbook as fact (I-027). That
writes a false "what worked" into the logbook of the repeat angler the strategy
targets, and it blocks `bite_mode` going to 25%. Judge: work/decisions.md
2026-12-16 (I-027, health pick 1 of 3).

Source: release, so this card only makes the symptom stop: a stale bait is no
longer copied, and the angler can see and change the bait. No new route, no
migration.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. A bite-mode catch never gets a stale bait. The default bait is the bait on the angler's newest catch at this spot (by `caught_at`, then `id`) that has a bait and was either caught in the last 12 hours or created since this session started; if there is none, the catch is saved with no bait. Reproduces the review: with only a 45-day-old "Crankbait" catch at the spot, a tap saves a catch with no bait (this fails on `main` today).
   Verify: integration: `spec/requests/bite_mode_spec.rb` "a 45-day-old bait is not copied onto a bite-mode catch" (red on main) and the updated "POST logs a private catch with now, the species and the last bait at the spot" (its bait catch moved inside 12 hours) · unit: `spec/services/bite_mode_session_spec.rb` "last_bait ignores a bait caught more than 12 hours ago", "last_bait picks the newest bait from the last 12 hours" (the existing "last_bait picks the newest catch at the spot with a bait" example, its times moved inside 12 hours) and "last_bait keeps a bait from this session even when it was caught over 12 hours ago"
2. The bite screen says which bait the next catch will get: "Bait: <bait>" when there is one, "Bait: none" when there is not, shown above the species buttons. The text is HTML-escaped.
   Verify: e2e: `e2e/journeys.spec.ts` "bite mode: log three fish in three taps, undo one, the logbook keeps them private" (shows "Bait: none" on open) · integration: `spec/requests/bite_mode_spec.rb` "shows the bait that will be saved", "shows Bait: none when there is no recent bait" and "escapes the bait on the bite screen"
3. The angler can change the bait for the session: "Change bait" opens a field; submitting "Spinnerbait" reloads the bite page with "Bait: Spinnerbait", the same session tally, and every following tap and "Other" log saves "Spinnerbait"; submitting it empty shows "Bait: none" and the next catches have no bait. The chosen bait wins over the default from criterion 1.
   Verify: e2e: same journey (set "Spinnerbait" before the first tap; the tally is unchanged by the reload; the logbook card shows "Spinnerbait") · integration: `spec/requests/bite_mode_spec.rb` "GET with a bait shows it and carries it on every bite form", "POST saves the bait the page sent", "Other saves the bait the page sent", "a blank bait saves no bait even with a recent bait at the spot" and "a bait over 100 characters is cut to 100"
4. The bait survives the non-Turbo path: a plain-HTML or Turbo Native (`:app`) log or undo redirects back to the bite page with the same `since` and `bait`, so the next tap saves the same bait.
   Verify: integration: `spec/requests/bite_mode_spec.rb` "the HTML fallback redirect keeps the session and the bait" and "the native app redirect keeps the session and the bait"
5. Nothing else about bite mode changes: refusals (404 for spots not owned, sign-in, terms, suspended poster, flag off), privacy (catches stay private, no coordinates on the page), the double-tap guard and undo all behave as before; a client-sent `bait_used`, `caught_at` or `public` is still ignored. The post-deploy gate and Sentry watch pass for its release.
   Verify: integration: the existing `spec/requests/bite_mode_spec.rb` and `spec/requests/bite_mode_qa_spec.rb` examples, unchanged except the two bait examples named in criterion 1 · `spec/routing/location_privacy_sweep_spec.rb` (bite page) · release: `bin/release-watch` post-deploy gate + 30-minute Sentry watch on the release

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- "Same day" is fixed as "caught in the last 12 hours" (`BiteModeSession::BAIT_WINDOW = 12.hours`). The app runs in UTC and users have no time zone column, so a calendar day would split a US evening session across two dates; 12 hours covers one outing without a time zone. "This session" = catches with `created_at >= since` (the existing session rule). `last_bait` becomes: `spot_catches.where.not(bait_used: [nil, '']).where('catches.caught_at >= ? OR catches.created_at >= ?', BAIT_WINDOW.ago, @since).order(caught_at: :desc, id: :desc).pick(:bait_used)`. Still one query; still only the current user's catches at this spot (the QA co-owner example must stay green).
- The bait travels as a new request param `bait` (not `bait_used`, so the existing "ignores ... bait_used ... sent by the client" example keeps its meaning). The controller reads it in one private method: if `params.key?(:bait)`, the bait is `params[:bait].to_s.strip.first(100).presence` (blank means "no bait"); if the key is absent, the bait is `@bite_session.last_bait`. `show` uses the same method to decide what to display. No other catch attribute becomes client-settable.
- Display: a `<p id="bite_bait" class="m3-bite-mode__bait">` between the tally and the species buttons, text exactly "Bait: <bait>" or "Bait: none", rendered with ERB escaping (no `html_safe`/`raw`).
- Change: a `<details class="m3-bite-mode__bait-change">` with `<summary class="m3-btn m3-btn--text">Change bait</summary>` holding a GET `form_with url: bite_catches_path, method: :get` with hidden `spot_id` and `since`, a text input `bait` (label "Bait / lure", `maxlength: 100`, `autocomplete: 'off'`, prefilled with the current bait) and a `m3-btn m3-btn--tonal` submit "Use this bait". It reloads `bite_mode#show`; no JavaScript, no new route, no Stimulus controller.
- Every bite form on the page carries the current bait as a hidden `bait` param (empty string when none): each species `button_to` (`params:`), the "Other" form and "Undo last" (in `_tally`, so the turbo-stream replacement keeps it; pass `bait` as a local). `respond_with_tally`'s redirect becomes `bite_catches_path(spot_id:, since:, bait:)`; omit `bait` from the URL only when it is nil.
- The bite page's "Done" link and the spot page's "Bite mode" link stay as they are (opening bite mode fresh uses the default rule).
- `docs/app_map.yml`: update the `catches` feature `summary`/`notes` sentence about bite mode's bait (default = recent bait at the spot, shown and changeable on the page). No new files, so no new globs. `docs/feature_flags.yml` is not edited (gate_integrity path; the existing entry's globs already cover the changed files).
- The I-026 snackbar change is not part of this card; do not edit `create.turbo_stream.erb` / `undo.turbo_stream.erb` beyond passing `bait` to the `_tally` partial.

## Out of scope
- A bait picker built from the angler's past baits (datalist/select of recent baits). DEFERRED: a later idea if anglers ask.
- Changing or backfilling catches already saved with a copied bait (existing user data; would need Scott and a separate card).
- How the logbook shows bait, the normal catch form, `catches#create`, `catch_params`.
- The stacked snackbars on phone (I-026, its own card).
- Advancing the `bite_mode` flag; flag-rollout reruns its anglers review after this releases.
- Any new route, page, migration, env var or outbound host.

## Notes for the developer
- Files: `app/services/bite_mode_session.rb`, `app/controllers/bite_mode_controller.rb`, `app/views/bite_mode/show.html.erb`, `app/views/bite_mode/_tally.html.erb`, `app/views/bite_mode/create.turbo_stream.erb` and `undo.turbo_stream.erb` (the `bait` local only), `app/assets/stylesheets/components/_bite_mode.scss` (bait line and change form; keep one column and the 72px buttons), `docs/app_map.yml`, `spec/services/bite_mode_session_spec.rb`, `spec/requests/bite_mode_spec.rb`, `e2e/journeys.spec.ts`.
- Test-first: write the request example "a 45-day-old bait is not copied onto a bite-mode catch" and the unit example "last_bait ignores a bait caught more than 12 hours ago" first and record them red. The S2F-039 examples that put the bait 1-3 days back ("POST logs a private catch ... last bait", unit "last_bait picks the newest catch at the spot with a bait") encode the bug: move their times inside 12 hours, do not delete them.
- `bite_mode_session_spec.rb` freezes time at 2026-06-01 06:00 UTC with `start` = now; to test the session branch, set `since` earlier (e.g. 13 hours before) and a catch created after `since` but with `caught_at` 13+ hours ago.
- The `since` clamp, the 3-second duplicate guard and undo are unchanged; `duplicate?` still ignores the bait.
- Invariants: spot privacy (own spots only via `current_user.spots.find`; the bait line and form render no coordinates; the privacy sweep's bite-page rows must stay green); `ensure_eula!` and `authenticate_user!` stay on, nothing skipped; catches stay `public: false`; N+1: `last_bait` stays one `pick` query, and `show` must not call it more than once per request (memoize in the controller).
- Bait is angler-typed text: escaped on output, stored as typed (stripped, max 100); it is the angler's own private data.
- In test an unset flag counts as on; the journey already runs with `bite_mode` on.
- SPEC_CLOCK: run the bite specs at utc-midnight and month-end; the 12-hour window crosses a UTC date there.

## Log
- 2026-12-16 refiner: created from I-027 (Source: release, Fixes S2F-039; judge notes in work/decisions.md 2026-12-16). Open questions: none.
- 2026-12-16 judge: approve (gate 1 round 1). 5 observable criteria, every Verify a real spec file (bite_mode_spec.rb, bite_mode_session_spec.rb, bite_mode_qa_spec.rb, location_privacy_sweep_spec.rb, journeys.spec.ts bite journey at :1001); no route, no migration, no gate path; showing and changing the bait is in I-027's evidence and proposal, so within Source: release scope; judge filled overlaps [S2F-042, S2F-043]. Runs first; S2F-042 waits for its merge. Judge note for review: a catch back-logged during the session with an old caught_at qualifies through the created_at branch; acceptable because the bait is now shown and changeable, but review should confirm the 12-hour window rule is what the specs pin.
- 2026-12-16T00:37Z orchestrator: approved -> in_dev; developer spawned on card/S2F-041-bite-mode-recent-bait.
- 2026-12-16T00:55Z orchestrator: PR 306 opened (head 8b21dee, CI gate green); in_review.
- 2026-12-16T01:00Z orchestrator: review approved at 8b21dee; in_qa.
- 2026-12-16T01:45Z orchestrator: QA pass (head b345c72, QA test-only commit); in_checks.
- 2026-12-16T02:00Z orchestrator: gate 2 at b345c72: Risk auto_merge/medium, Privacy pass (1 LOW), Visual fail (bait input browser-default inset border). Fresh developer for ## Visual; attempts.review += 0 (check failure).
- 2026-12-16T02:15Z orchestrator: Visual fix pushed (97aa985, CI gate green); back to in_review.
- 2026-12-16T02:20Z orchestrator: re-review approved at 97aa985; in_qa (Visual and Privacy re-run alongside).
- 2026-12-16T02:35Z orchestrator: QA pass round 2 (97aa985), Visual pass, Privacy pass (1 LOW); in_checks, risk re-score.
- 2026-12-16T02:55Z orchestrator: gate 2 at 97aa985: Risk auto_merge/medium (11/11, CI gate success), Visual pass, Privacy pass (LOW only). ready_to_release; PR mergeable clean on c79abf5.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/306 (branch card/S2F-041-bite-mode-recent-bait, head 8b21dee). Assignee scottmascio2115 is set. The review request failed with 422 because Scott is the PR author.
- Quick checks (2026-12-16, worktree /home/user/wt/S2F-041; cloud session, so no system specs or Playwright): `bin/verify --fast` passed. Its first run found 3 rubocop offenses in the spec, fixed in 8b21dee, and `bin/rubocop` on the changed files is now clean. `bin/lint` passed (erb_lint, ESLint, tsc over e2e, migration guard). `bin/tests-accompany-code --base origin/main` ok. `bin/changed-lines-coverage --only ruby`: 11/11 lines and 6/6 branch arms. `config/mutation.yml` lists no bite-mode file. `yarn test` was not needed because app/javascript is untouched.
- SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: bite_mode_session_spec, bite_mode_spec and bite_mode_qa_spec all pass (72 examples, 0 failures each). `spec/routing/location_privacy_sweep_spec.rb` also passes.
- CI gate on 8b21dee: green (2026-12-16). Also green: RSpec (non-system), RSpec (system) and Playwright e2e, which includes the extended bite journey.
- Red first (commit fd9090c, `bin/rspec spec/services/bite_mode_session_spec.rb spec/requests/bite_mode_spec.rb` on main code; 60 examples, 16 failures):
  - bite_mode_session_spec.rb "last_bait ignores a bait caught more than 12 hours ago": expected nil, got "Jig"
  - bite_mode_session_spec.rb "last_bait keeps a bait from this session even when it was caught over 12 hours ago": expected "Back-logged frog", got "Before session"
  - bite_mode_spec.rb "a 45-day-old bait is not copied onto a bite-mode catch": expected bait_used nil, had "Crankbait"
  - "POST saves the bait the page sent": had bait_used "Chatterbait", expected "Spinnerbait"
  - "Other saves the bait the page sent": had bait_used nil, expected "Cut shad"
  - "a blank bait saves no bait even with a recent bait at the spot": had "Chatterbait", expected nil
  - "a bait over 100 characters is cut to 100": expected "x"*100, got nil
  - "the HTML fallback redirect keeps the session and the bait" and "the native app redirect keeps the session and the bait": redirect_to failed because the URL had no bait
  - "shows the bait that will be saved", "shows Bait: none when there is no recent bait", "GET with a bait shows it and carries it on every bite form", "reads the default bait once per page": `#bite_bait` missing (nil)
  - "escapes the bait on the bite screen": body did not include "Bait: &lt;script&gt;..."
  - "offers a Change bait form that reloads this page for the same session": `details.m3-bite-mode__bait-change` missing
  - "carries an empty bait on every bite form when there is none": no hidden `bait` input
  - The two updated S2F-039 examples ("POST logs ... last bait at the spot" and unit "last_bait picks the newest bait from the last 12 hours", times moved inside 12 hours) still pass on main, as expected: they had encoded the bug.
  - Spec mechanics fixed during green: two examples failed at first for the wrong reason (`parsed_body` is a String for a turbo stream, and `include` was used on a Nokogiri node). Both were fixed in the code commit and asserted the same thing afterwards.
- bin/e2e: not run (Playwright cannot start in a cloud session). The journey "bite mode: log three fish in three taps, undo one, the logbook keeps them private" was extended (Bait: none on open, Change bait to Spinnerbait, since kept, tally unchanged, both logbook cards show Spinnerbait). It type-checks under `bin/lint` tsc. CI gate is its proof.
- Files: app/services/bite_mode_session.rb, app/controllers/bite_mode_controller.rb, app/views/bite_mode/{show.html.erb,_tally.html.erb,create.turbo_stream.erb,undo.turbo_stream.erb}, app/assets/stylesheets/components/_bite_mode.scss, docs/app_map.yml (catches summary/notes), spec/services/bite_mode_session_spec.rb, spec/requests/bite_mode_spec.rb, e2e/journeys.spec.ts.
- For the reviewer:
  - (a) `bait_param` in the controller decides the redirect `bait`. It is `''` when the page sent a blank bait, so a non-Turbo reload keeps the "none" choice instead of falling back to the default. It is nil, and so left out of the URL, only when no `bait` key was sent and there is no default. Without the `''` case, an HTML-path angler who cleared the bait would get the default back after one tap, which breaks criterion 3.
  - (b) `bait` is memoized with `defined?(@bait)`, so `show` and `create` call `last_bait` at most once. The spec "reads the default bait once per page" pins this.
  - (c) "Change bait" `<details>` sits below "Other species", above "Done", so the 72px species buttons stay directly under the bait line.
  - (d) The judge's back-logged-catch note: the unit spec "last_bait keeps a bait from this session even when it was caught over 12 hours ago" pins the created_at branch. "last_bait ignores a bait caught more than 12 hours ago" (12h + 1s) and "keeps a bait caught exactly 12 hours ago" pin the window edge.
- Round 2 (2026-12-16, fixing ## Visual), head 97aa985 (merged origin/main, work/ files only, as cd3dc4d). CI gate on 97aa985: green.
  - Visual finding 1 (bait field draws the browser's 2px inset bevel): fixed. `#bite_mode_bait` now has `m3-input m3-bite-mode__input`, so it gets the app's 1px `--md-sys-color-outline` border, M3 hover and focus colours, transparent background and on-surface text. The old `.m3-bite-mode__input` rule (min-height, width, padding, radius, font-size, all of which `.m3-input` already sets) is replaced by `.m3-input.m3-bite-mode__input { margin-bottom: 0 }`, because the form's flex gap does the spacing. Files: app/views/bite_mode/show.html.erb, app/assets/stylesheets/components/_bite_mode.scss, spec/requests/bite_mode_spec.rb.
  - Red first (83ee33d): `bin/rspec spec/requests/bite_mode_spec.rb -e "M3 input style"` failed with `expected ["m3-bite-mode__input"] to include "m3-input"`. It passes after fix commit 97aa985. A request spec can only pin the class; the rendered border needs a Visual re-run.
  - Quick checks (2026-12-16): `bin/verify --fast` exit 0, `bin/lint` exit 0, `bin/tests-accompany-code --base origin/main` ok, `yarn build:css` ok (`.m3-input.m3-bite-mode__input{margin-bottom:0}` in the build). Bite specs: 85 examples, 0 failures. bite_mode_spec.rb passes at SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (43/43 each). bin/e2e not run (cloud session); CI Playwright is part of the green gate.

## Review
- History: round 1 approve at 8b21dee (diff dcf8ab8..8b21dee, 0 findings); round 2 (this one).

Verdict: approve

Round 2, full review of `git diff c79abf5 97aa985` (origin/main c79abf5d8811 = merge base, head 97aa98557bf3). Not a clean catch-up merge only, so no diff-identity shortcut, but: `git diff dcf8ab8 b345c72` and `git diff c79abf5 cd3dc4d` are identical ignoring `index` lines (the merge brought only work/ files), so the new code is the Visual fix 83ee33d + 97aa985 alone. QA commit b345c72 only adds examples (bite_mode_qa_spec.rb +150, bite_mode_session_spec.rb +9, no lines removed). CI gate on 97aa985: completed / success.

Findings: none.

Checked (round 2 delta):
- Visual finding 1: `#bite_mode_bait` now carries `m3-input` (app/views/bite_mode/show.html.erb:45), so it gets the shared 1px outline border, hover/focus colours, width 100%, min-height 56px and 1rem font from components/_forms.scss; the old `.m3-bite-mode__input` sizing rule is dropped as redundant and replaced by `.m3-input.m3-bite-mode__input { margin-bottom: 0 }` (_bite_mode.scss:87-91, comment true: the form's flex gap spaces it). The species select and buttons are untouched. Layout effect needs the Visual re-run; a request spec can only pin the class.
- Test-first: failing spec 83ee33d precedes fix 97aa985; `## Dev` has the Red first line. The new example asserts on the rendered class and fails without the change.
- Scope: only files in the card's list; no route, param, flag, gate path or app_map change needed (no new files).

Review-only principles: 1 ok, 2 n/a (owner-only page), 3 ok (no disabled checks), 4 n/a, 5 ok (change-bait form is a GET reload, not in a turbo-frame), 6 n/a, 7 n/a, 8 n/a, 9 ok (class assertion fails without the change, no stubs), 10 ok (own private catches only), 11 ok (m3-input is width 100%, one column; the bite journey runs on the Pixel 7 project), 12 ok.

Optional:
- Carried from QA/Privacy (non-blocking, out of this round): `params[:bait].to_s` accepts an array/hash on a forged request; `bait` in the query string could be added to filter_parameter_logging.

## QA
- History: round 1 pass at b345c72 (QA test-only commit on 8b21dee; 11 request + 1 unit examples added, array/hash `bait` minor finding); round 2 (this one), 2026-12-16, head 97aa985 (Visual fix: `m3-input` on the bait field). No QA commits this round.

Delta since b345c72: app code changed only in `show.html.erb` (one class added) and `_bite_mode.scss` (sizing rule swapped for `.m3-input.m3-bite-mode__input { margin-bottom: 0 }`), plus the developer's request example "draws the bait field with the app's M3 input style, not the browser's bevel". The merge cd3dc4d brought only work/ files.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | No stale bait; default = newest recent bait (12h or this session) | pass | Dev's and QA's round-1 unit and request examples are unchanged and green at 97aa985 (bite_mode_session_spec, bite_mode_spec "a 45-day-old bait is not copied...", bite_mode_qa_spec "the session bait (S2F-041)"). |
| 2 | Bite screen shows "Bait: <bait>" / "Bait: none" above species, escaped | pass | "shows the bait that will be saved", "shows Bait: none...", "escapes the bait on the bite screen" are green. Live (PORT 3141, qa-angler, QA Private Honey Hole 508, Chrome at 1280 and Pixel 7): `bait=Spinnerbait` shows "Bait: Spinnerbait" above the species buttons. Screenshots: /tmp/s2f041_qa2/{desktop,mobile}-open-focus.png. |
| 3 | Change bait: reload keeps tally, chosen bait wins, blank = none | pass | The round-1 request examples are green. Live: Change bait opens the field, prefilled "Spinnerbait". The computed style now matches `.m3-input`: 1px solid outline border (it was a 2px inset bevel), 56px tall, margin-bottom 0, and no horizontal overflow (412/412 mobile, 1265/1280 desktop). Submitting it empty reloads `/catches/bite?spot_id=508&since=<same>&bait=` with "Bait: none". New example "draws the bait field with the app's M3 input style..." asserts the class and fails without it (dev's red commit 83ee33d). |
| 4 | HTML and native (`:app`) log/undo redirect keep since and bait | pass | "the HTML fallback redirect keeps the session and the bait", "the native app redirect keeps the session and the bait", and QA's redirect and undo examples are green. This round did not touch the controller. |
| 5 | Nothing else changes | pass (release part pending) | bite_mode_spec.rb, bite_mode_qa_spec.rb and location_privacy_sweep_spec.rb are green. The species select and buttons are untouched by the CSS change. Post-deploy gate + Sentry watch: release-watcher's job after merge. |

Clock: the 4 card spec files (187 examples) pass at the default clock and at SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.

Gates: `bin/verify --fast` passed. `bin/spec-for --no-system` over the 7 changed app files passed: 150 RSpec examples and Vitest 13/13. On 97aa985, `Tests accompany code` and `CI gate` are success. CI gate covers the system specs and the Playwright bite journey, which were not run locally (Playwright's bundled browser is missing; the live check used system Chrome). No bite file is in config/mutation.yml.

Carried (non-blocking, unchanged): an array or hash `bait` param on a forged request is saved as its inspect string; Privacy LOW says `bait` is in the query string and not in filter_parameter_logging. Rendered look is for the Visual re-run. My full-page screenshot shows the fixed Mark Spot FAB over the field, but that is an artefact of how full-page capture stitches the page, not something this change does.

Verdict: pass

## Risk
- History: round 1 auto_merge/medium at b345c72 (27 points, 100% changed-line coverage, 0 gaps); round 2 (this one), head 97aa985.

Verdict: auto_merge

- Tier: medium, 27 structural points (+15 raw_coordinates flag on app/services/bite_mode_session.rb, a path match; the diff adds no coordinate rendering; +12 size, 12 files, 491 lines).
- Changed-line coverage: 100.0% (11/11 Ruby lines), tier needs 90%.
- Local run: `bin/rspec` without system specs (cloud session, no Chrome): 4686 examples, 0 failures, 63 pending. System specs and Playwright rely on `CI gate`.
- CI gate on 97aa985: completed / success (RSpec system and non-system, Playwright e2e, Brakeman, RuboCop, Tests accompany code all success).
- Hard stops: none. No migration, route, flag file, gate path or ios/ change.
- Gaps: 0. Sanity check: the delta since round 1 is a CSS class and one SCSS rule; no coordinates rendered; privacy sweep green.
- Non-blocking note (from QA): an array or hash `bait` param is saved as its inspect string; forged requests only, own private data.

## Visual
- History: round 1 fail at b345c72 (the bait input drew the browser's inset bevel border); round 2 (this one), 2026-12-16, branch head 97aa985 vs origin/main c79abf5.

Setup: one worktree (/home/user/wt/S2F-041-visual, now removed), scratch DB spot2fish_visual_s2f-041 (seeded, now dropped), port 3241, `FEATURE_BITE_MODE=on`, dev login = seeded user 1. Before the baseline I added one private catch with bait "Chatterbait", caught 1 hour earlier, at user 1's spot 6, so the default-bait state could render. Spot 7 has only an old bait.

Pages: the default list (`/`, `/discover`, `/feed?seed=1&at=…`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`) plus `/catches/bite?spot_id=6`, `/catches/bite?spot_id=7`, `/catches/bite?spot_id=6&bait=Spinnerbait`, `/catches/bite?spot_id=7&bait=<100 x>` and `/spots/6`, each at desktop (Desktop Chrome 1280) and mobile (Pixel 7, 412). I also scripted branch-only views at both viewports, in light and dark: "Change bait" opened, the input focused, and the page scrolled to the bottom. I read the computed styles and checked for horizontal overflow.

Comparison, run twice with the same result both times: 22 snapshots identical, 8 different. The 8 are the four bite pages at both viewports, the same set and the same differences as round 1. Images are in /tmp/s2f041v/{run1,run2,extra}/.

| Page / viewport | Difference | Class |
|---|---|---|
| `/catches/bite?spot_id=6` desktop + mobile | "Bait: Chatterbait" line between the tally and the species buttons, and a "Change bait" text button above Done | intended: criteria 2 and 3 |
| `/catches/bite?spot_id=7` desktop + mobile | "Bait: none" (the old bait is not shown) and Change bait | intended: criteria 1 and 2 |
| `…&bait=Spinnerbait` desktop + mobile | "Bait: Spinnerbait" | intended: criterion 3 |
| `…&bait=xxx…` (100 chars) desktop + mobile | the bait wraps over 3 lines in its column; no horizontal scroll (412/412; 1265 within 1280) | intended: criterion 2 |
| Every other page, both viewports | none | n/a |

The round 1 breakage is fixed. `#bite_mode_bait` now draws a flat 1px solid border with no bevel: outline token rgb(189,189,189) in light, rgb(95,95,95) in dark. It has a 4px radius, a transparent background, on-surface text (rgb(33,33,33) light, rgb(224,224,224) dark), and is 56px tall, the same as the app's `.m3-input`. On focus it shows the primary-colour focus ring (rgb(21,101,192) light, rgb(144,202,249) dark). It is full column width (356px on phone, 536px on desktop), lines up with the species buttons and the tonal "Use this bait" button, and is readable in dark mode. When the page is scrolled to the bottom with the form open, the input, the submit button and Done sit clear of the Mark Spot FAB and the bottom nav on both viewports (on phone, Done ends at y=711, the FAB starts at 715 and the nav at 773). The species buttons keep 72px, filled M3, in one column. After-shots: /mnt/project-files/tech-debt-2026-12-16/S2F-041/phone-change-bait-open.png and desktop-change-bait-open.png (light, spot 6, Change bait open, scrolled to the bottom); dark variants in /tmp/s2f041v/extra/*-dark-*.

Noise: none between the two runs. Full-page captures draw the fixed FAB and bottom nav over the lower page. That comes from how full-page screenshots work; it was there on main too and is not a regression.

Breakage: none.

Verdict: pass

## Privacy
privacy-auditor, 2026-12-16, PR 306 b345c72 vs dcf8ab8: 1 finding (HIGH 0 / MEDIUM 0 / LOW 1). No HIGH, so the check passes.
- LOW app/controllers/bite_mode_controller.rb:61-79 and the "Change bait" GET form in app/views/bite_mode/show.html.erb: bait is free text and travels in the query string (request logs, history, Referer). Angler's own data on an owner-only page, no third-party sink; `bait` is not in filter_parameter_logging.rb. Consider filtering `bait` or a POST form. Not a leak today.
- Clean: no raw coordinates in changed app files; no new route/public surface; set_spot stays current_user.spots.find; last_bait scoped to the user's own catches at the spot; bait escaped and capped at 100; created catches stay private.
- Re-audit 2026-12-16 at 97aa985 vs c79abf5: same single LOW (bait in the GET query string / redirect; not in filter_parameters), everything else clean (no coordinates, owner-scoped, escaped, no new surface). Pass.

## Release
- 2026-12-16 releaser: merged PR 306 (squash) at head 97aa985 as 021085eb768313b69deccd00232bbd582ac9e8ba. Re-checked: QA pass, Risk auto_merge, hard_stops [] from bin/risk-score on the sha, Visual pass, Privacy LOW only, CI gate success, PR mergeable clean and up to date with main (c79abf5). touches_schema false. Previous release v180 (c79abf5d8811, "Set FEATURE_WINBACK_EMAIL config vars"), seen live and equal to origin/main before the merge. Deploy is Heroku auto-deploy; release-watcher next.

Release watch (release-watcher, 2026-12-16): Status: released
- Merge 021085eb768313b69deccd00232bbd582ac9e8ba; Heroku v181 (succeeded, live 2026-12-16T02:33:20Z); previous v180 (c79abf5d8811).
- Post-deploy gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49702597903 (Post-deploy gate 021085eb, completed / success).
- Sentry watch: healthy, 30 minutes, 16 checks, ended 03:04Z; no new issues, no regressions. monitor.yml latest run (2026-12-14) green and before the release.
- Nothing undone; no fix idea. This release passes for fixes_release S2F-039 (the loop marks S2F-039 released).
