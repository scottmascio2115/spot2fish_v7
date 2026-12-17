---
id: S2F-070
title: The trip form stops promising invites, and stops keeping the email addresses typed into it
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-043
branch: card/S2F-070-trip-form-no-emails-field
depends_on: []
touches_schema: false
ios: false              # the trip form is a web page the shell renders; nothing under ios/
flag: trip_form_without_emails
hard_stop: []           # one new docs/feature_flags.yml entry, off, class ui: inside the NewFlagEntries exemption. No spec file deleted, config/mutation.yml untouched, no migration, no row deleted.
overlaps: [S2F-062]     # both edit e2e/journeys.spec.ts and docs/app_map.yml (S2F-062 is in_checks); rebase on it if it merges first
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test, flag-rollout]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 1, refine: 0 }
risk: auto_merge/low
pr: 324
---

## Why
The new-trip form (`app/views/trips/_form.html.erb:40-42`) has a "Participants" section with an
"Emails" field whose supporting text says "Add email addresses separated by a comma. Each
recipient will receive an invite to the trip." Nobody is invited: `Trip::INVITES_ENABLED = false`
(`app/models/trip.rb:34`), so no job is queued, no account or membership is created, and no
email or push goes out. `TripsController#add_emails_to_trip` still saves every typed address to
`trip_emails`, which nothing reads. Anglers think they invited their buddies and wait for them,
and we keep email addresses of people who never signed up, for no use (idea I-043; judge pick
2026-12-16, first slice only).

This card removes the field and its promise and stops writing `trip_emails`, behind a flag. It
deletes nothing: the switch, the `after_create` hook, the dead jobs, the mailer, their specs,
`config/mutation.yml` and the `trip_emails` table and its existing rows all stay as they are.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. With `trip_form_without_emails` on, an angler creating a trip sees no "Participants" heading, no "Emails" field and no "will receive an invite" text on the form, on desktop and phone; they can still name the trip, pick dates, add spots and save it, and the trip and its spots are there after a reload.
   Verify: e2e: `e2e/journeys.spec.ts` "trips: create with spots, only the creator can delete, invites send nothing" (updated: asserts `#trip_emails` has count 0 and the text /receive an invite/i is absent, no longer types an address) · system: `spec/system/trips_spec.rb` "creates a trip with dates and a spot, with no participants field" (replaces "creates a trip with dates, a spot, and a participant", across viewports) · integration: `spec/requests/trips_spec.rb` "new shows no Emails field or invite text when trip_form_without_emails is on"
2. With the flag on, a create request that still carries `trip[emails]` (an old cached form, or a hand-made request) creates the trip exactly as one without it (same redirect to `/trips`, same "Trip was successfully created." notice, spots attached) and stores no `trip_emails` row; nobody is invited (no job queued, no account or membership for the addresses, no email, no push).
   Verify: integration: `spec/requests/trips_spec.rb` "ignores trip[emails] when trip_form_without_emails is on: no trip_emails, no job, account, membership, push or email" · controller: `spec/controllers/trips_controller_spec.rb` "does not create trip emails when trip_form_without_emails is on"
3. With the flag off for the angler, the form and the create action behave exactly as today: the field and its text show, valid addresses are stored in `trip_emails`, a list with any invalid address stores none, and still nobody is invited.
   Verify: integration: `spec/requests/trips_spec.rb` existing examples "adds valid participant emails", "invites nobody: no job, account, membership, push or email for the listed addresses", "skips all emails when any one is invalid", moved unchanged into a `context 'with trip_form_without_emails off'` that stubs the flag, plus a new "new shows the Emails field when trip_form_without_emails is off" · controller: `spec/controllers/trips_controller_spec.rb` existing "creates a new trip emails" / "adds emails to the trip" / "does not add emails to the trip", moved into the same flag-off context
4. Trips that already have stored `trip_emails` rows are untouched by the flag either way: they still list, show and delete as today (deleting the trip still removes its rows).
   Verify: integration: `spec/requests/trips_spec.rb` existing "destroys a trip that has invited emails" still green with the flag on (the test default)
5. The trip pages keep their guards: a signed-out visitor posting to `/trips` is sent to sign-in, a user who has not accepted the terms is sent to the terms page, and creating a trip with the flag on adds no queries per spot (no N+1).
   Verify: integration: `spec/requests/trips_spec.rb` existing "redirects a guest to sign in" and a new "new sends a user without terms to the EULA page"; existing `spec/requests/trips_query_growth_spec.rb` still green
6. With the flag on, an angler with no trips sees no "invite" in the `/trips` empty state; it reads "Group your spots into a trip: set the dates and pin the spots." With the flag off it reads as today.
   Verify: integration: `spec/requests/trips_spec.rb` "empty state does not mention inviting when trip_form_without_emails is on" (plus the flag-off case in the same context as criterion 3)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Flag: `FeatureFlag.enabled?(:trip_form_without_emails, current_user)`. On = the new behaviour (no field, nothing stored). It starts off in production (`FEATURE_TRIP_FORM_WITHOUT_EMAILS` unset; never set it anywhere outside tests in this PR, or the registry exemption no longer applies). In test an unset flag counts as on, so `bin/e2e` and the system spec see the new form; stub `FeatureFlag.enabled?` for the off cases.
- New `docs/feature_flags.yml` entry appended after `spot_patterns`, nothing else in the file touched, only fields in `NewFlagEntries::FIELDS` (no `stage:`, no `killed:`):
  ```yaml
    trip_form_without_emails:
      added: "<merge date>"
      summary: Trip form without the Emails field or its invite promise; typed addresses are no longer stored in trip_emails (S2F-070).
      class: ui
      code:
        - app/views/trips/_form.html.erb
        - app/controllers/trips_controller.rb
        - app/views/trips/_empty_state.html.erb
      metric: none (health; removes a false promise and stops collecting non-members' email addresses)
  ```
- View: in `app/views/trips/_form.html.erb`, wrap the `<h5>Participants</h5>` heading and the `f.md_textarea :emails` call in `<% unless FeatureFlag.enabled?(:trip_form_without_emails, current_user) %>`. Remove nothing else; the old markup stays verbatim inside the flag-off branch so retiring the flag later is a deletion.
- Controller: in `TripsController#create`, call `add_emails_to_trip(@trip.reload)` only when the flag is off for `current_user`. Leave `add_emails_to_trip` and its helper methods, `trip_params` (which never permitted `:emails`) and the rest of `create` as they are. Do not raise, flash or log anything when `trip[emails]` arrives with the flag on: it is silently ignored.
- Model, jobs, mailer, switch: `Trip` (including `attr_accessor :emails`, `has_many :trip_emails`, `INVITES_ENABLED` and `after_create :trip_summary_kickoff_worker`), `TripEmail`, `AddUserToTrip`, `TripSummaryKickoffJob`, `TripSummaryMailer` and its views are not edited. No spec file is deleted; `config/mutation.yml` is not edited (doing either is `gate_integrity` per `bin/risk-score`).
- Existing specs that pin today's email behaviour are moved, unchanged, into a flag-off context (stub `FeatureFlag.enabled?` to return false for `:trip_form_without_emails`, true for anything else), not loosened or deleted. The `spec/requests/trips_spec.rb` "invites nobody" example must stay in that file: `config/mutation.yml` runs it against `Trip#trip_summary_kickoff_worker`.
- `e2e/support/backdoor/commands.rb#trip_invites` is unchanged. The journey keeps calling it (now with the invitee address it no longer types) and expects `stored_emails: []`, `members: 1`, `accounts_for_invitees: 0`, `invite_jobs: 0`, `invites_enabled: false`, plus `mailFor(invitee)` empty. Keep the existing "sleep-ok" wait; it still proves no invite job runs.
- `docs/app_map.yml` `trips` feature: rewrite the summary to "Group your spots into a trip with dates; members can view it and only the creator can delete it. The Emails field (stored in trip_emails, never sent: Trip::INVITES_ENABLED is false) is hidden and no longer stored behind flag trip_form_without_emails; an AI trip summary email exists but is switched off with invites." Add no files (none are new).
- No migration, no new route, no new copy anywhere except the one empty-state sentence below.
- Judge: (open question 1) Yes, the `/trips` empty state is in this card, behind the same flag. Its "bring your crew along ... invite anglers" is the same false promise: nothing in the app adds another angler to a trip today (`Trip` has `trip_users`, but no controller or form writes them for anyone but the creator), and strategy theme 1 (trust) and theme 3 (empty states, rough edges in trips) both cover it. In `app/views/trips/_empty_state.html.erb:6`, with the flag on render exactly "Group your spots into a trip: set the dates and pin the spots." and with it off keep today's sentence verbatim (same `unless FeatureFlag.enabled?` / else shape as the form, so retirement is a deletion). This is not a brand-voice call for Scott: it removes a claim and keeps the existing plain words ("spots", "trip", "dates"); it adds no new promise. Do not mention crew or invites again until I-039 ships a real invite; that card owns any new invite copy. Same `.m3-empty-state` markup, button and icon unchanged.

## Open questions
None open. Q1 answered by the judge in Design decisions (Judge:). Original question, kept for the record:
1. The empty state on `/trips` (`app/views/trips/_empty_state.html.erb:6`) also says "...set the dates, pin the spots, and invite anglers." That is the same false promise, but the judge's slice named only the form. Proposed answer: include it in this card behind the same flag, changing the sentence to "Group your spots into a trip: set the dates and pin the spots." (one more criterion: "with the flag on, an angler with no trips sees no 'invite' in the empty state", Verify: integration `spec/requests/trips_spec.rb` "empty state does not mention inviting when trip_form_without_emails is on", and add `app/views/trips/_empty_state.html.erb` to the flag entry's `code:`). If the judge says no, leave the empty state for I-039 and drop this question.

## Out of scope
- Deleting `TripSummaryKickoffJob`, `AddUserToTrip`, `TripSummaryMailer` and its views, `Trip::INVITES_ENABLED`, the `after_create` hook, their specs and their `config/mutation.yml` entry: `gate_integrity`, needs Scott (judge, 2026-12-16). DEFERRED, not carded.
- Dropping the `trip_emails` table or deleting its existing rows: `user_data_deletion`, needs Scott. DEFERRED, not carded. The table stays, unread.
- Removing the `attr_accessor :emails` or the `add_emails_to_trip` code path: that is the flag's retirement, after it has been on for everyone for 3 days (flag-rollout cleanup).
- A working invite (I-039, link-based, its own `trip_invites` table; must not reuse `trip_emails`).
- Native iOS work.

## Notes for the developer
- Files: `app/views/trips/_form.html.erb`, `app/views/trips/_empty_state.html.erb`, `app/controllers/trips_controller.rb`, `docs/feature_flags.yml`, `docs/app_map.yml`, `spec/requests/trips_spec.rb`, `spec/controllers/trips_controller_spec.rb`, `spec/system/trips_spec.rb`, `e2e/journeys.spec.ts`.
- Invariants: `ensure_eula!` and `authenticate_user!` stay on (`TripsController` skips neither); N+1: no new queries (one flag read per request, no DB); no Skipper/AI path touched (trip summaries stay switched off), so the AI caps are unaffected; no spot coordinates involved.
- Red first: the flag-on request/controller examples and the updated journey and system spec fail today (field present, rows stored); the flag-off examples are moved guards and pass before and after.
- `/trips/new` is not in the visual-diff page list (`e2e-visual/visual.spec.ts` has `/trips` only), so no baseline update is expected for it; `/trips` is in the list and its empty state now changes with the flag on, so the visual-reviewer must look at `/trips` for a user with no trips with the flag on (judge: Q1 answered yes); one sentence of text, no layout change expected.
- Before merging, the orchestrator can read `bin/risk-score`: if it reports `gate_integrity` for the registry entry, stop and send the card to Scott rather than working around it.

## Log
- 2026-12-16 refiner: created (I-043 slice 1 only, per judge 2026-12-16)
- 2026-12-16 judge: approve (gate 1 round 1); Q1 answered yes: /trips empty state included behind the same flag as criterion 6, copy "Group your spots into a trip: set the dates and pin the spots."

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/324 (branch `card/S2F-070-trip-form-no-emails-field`, from origin/main 4f35754). Assigned to scottmascio2115. The review request returned 422 because Scott is the PR author.
- Quick checks passed (2026-12-16): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` (ok), `bin/risk-score --base origin/main` (auto_merge, tier low, changed-line coverage 100%, no gate_integrity), `bin/app-map --check`, flag registry specs (`spec/agent_loop/flag_registry_spec.rb`, `flag_rollout_spec.rb`). New and moved specs passed with SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (48 examples, 0 failures each).
- CI gate: green on head 12515d4 (2026-12-16). The Playwright e2e trips journey, RSpec (system), RSpec, Tests accompany code and changed-lines checks are all green.
- Red first (commit 9b15788, before any code change):
  - `bin/rspec spec/requests/trips_spec.rb:75` "new shows no Emails field or invite text when trip_form_without_emails is on" -> `expected "<!DOCTYPE html>..." not to include "trip_emails"`
  - `bin/rspec spec/requests/trips_spec.rb:106` "ignores trip[emails] when trip_form_without_emails is on: ..." -> `Failure/Error: expect(TripEmail.count).to eq(0) expected: 0`
  - `bin/rspec spec/requests/trips_spec.rb:53` "empty state does not mention inviting when trip_form_without_emails is on" -> `expected "<!DOCTYPE html>..." to include "Group your spots into a trip: set the dates and pin the spots."`
  - `bin/rspec spec/controllers/trips_controller_spec.rb:175` "does not create trip emails when trip_form_without_emails is on" -> `Failure/Error: expect(TripEmail.count).to eq(0) expected: 0`
  - `spec/system/trips_spec.rb` "creates a trip with dates and a spot, with no participants field" and the `e2e/journeys.spec.ts` trips journey (`#trip_emails` count 0, `stored_emails: []`) could not run here (no browser). They fail without the change because the field is rendered and the journey's backdoor would see the stored address. CI runs them.
  - The flag-off examples are existing specs moved unchanged as guards. They pass before and after the change, as the card expects.
- bin/e2e: not run locally (no browser in this session). CI `Playwright e2e` is green on 12515d4, and that run includes the updated trips journey.
- Files: `app/controllers/trips_controller.rb`, `app/views/trips/_form.html.erb`, `app/views/trips/_empty_state.html.erb`, `docs/feature_flags.yml` (one entry appended after `spot_patterns`, `added: "2026-12-16"`, correct this if the merge falls on a later day), `docs/app_map.yml` (trips summary), `spec/requests/trips_spec.rb`, `spec/controllers/trips_controller_spec.rb`, `spec/system/trips_spec.rb`, `e2e/journeys.spec.ts`.
- For the reviewer:
  - The empty state uses `unless FeatureFlag.enabled? ... else`, the shape the card asks for, with today's sentence in the flag-off branch first. erb_lint accepts it.
  - The long request example name is split with `\` string continuation to satisfy Layout/LineLength. The full description is unchanged.
  - Extra request examples were added beyond the Verify lines: a guest POST is refused and creates nothing, and a trip with existing `trip_emails` rows still lists and shows with the flag on.
  - The EULA guard redirects to `/` with "Please agree to terms and conditions.", as ApplicationController does today. There is no separate terms page.

## Review
History: round 1: approve at 12515d4 (base 4f35754), no findings; full notes below. Round 2: approve at 64a87d0, diff identity same vs 4f35754..84b24c9, CI gate success. Round 3: this one.

Diff identity: same. `git diff 7b5335be787e27fd734b0cd2172b71107d12959e 64a87d05bdbb113736ab0b9b9dd973b0efcde44b` and `git diff 1abbbe6827bebc1304b9d1f3b029b73ededfdd97 6a667cc2338a4c524e17cabc4f19bf60b8d4ba97` are identical, ignoring `index` lines (1abbbe6 = merge-base with origin/main; catch-up onto a records-only main commit). CI gate: success on 6a667cc. The earlier verdict stands.

Verdict: approve

Findings: none.

Round 1 notes (reviewed 4f35754..12515d4):

Reviewed `git diff 4f3575419b36f56c66db866f6c013f8a1d10b280 12515d4159ddac838833cea5201c1c1981c14709` (merge-base = origin/main 4f35754, head 12515d4). CI gate: success on 12515d4 (RSpec, RSpec (system), Playwright e2e, Tests accompany code, RuboCop, ERB lint, Brakeman all success).

Round 1 verdict: approve, no findings.

Checked:
- Criteria 1-6 each have the named test, and the flag-on tests fail without the change (field rendered and `trip_emails` rows written on main). Criterion 1: request, system spec (inside `across_viewports`), journey. Criterion 2: request plus controller (`valid_params` carries `emails`). Criterion 3: the existing examples were moved unchanged into a flag-off context that stubs only `:trip_form_without_emails` (`and_call_original` for other flags), and the "new shows the Emails field" example was added. Criterion 4: "destroys a trip that has invited emails" was kept, plus a new list/show example. Criterion 5: the guest POST and EULA examples were added; `trips_query_growth_spec` is untouched and green. Criterion 6: both empty-state branches are tested.
- No test was deleted, skipped or loosened. The "invites nobody" example still lives in `spec/requests/trips_spec.rb`, so the `config/mutation.yml` entry for `#trip_summary_kickoff_worker` still has a killer. `config/mutation.yml` was not touched.
- The code follows the design decisions exactly. The controller guard is one line. `trip_params`, `add_emails_to_trip`, Trip, the jobs and the mailer were not edited. The form and empty-state markup were kept verbatim in the flag-off branch. The flag entry was appended after `spot_patterns` with only allowed fields (no `stage`/`killed`). The `app_map.yml` trips summary uses the card's wording and adds no files. The flag defaults to off outside test (`lib/feature_flag.rb`), and no env var is set anywhere.
- Auth: `authenticate_user!` and `ensure_eula!` are still in place, with nothing skipped. There is no new route, host, env read or logging. No N+1: the flag read is a single env read per request.
- TDD: 9b15788 (tests only) comes before 0b3c685 (code). `## Dev` has Red first lines. The system and e2e tests could not be run red locally; the Dev section explains why they fail without the change, and CI ran them green after the change.
- Commit messages and PR text contain no personal details.

Optional:
- `docs/feature_flags.yml` `added: "2026-12-16"`: correct it to the merge date if the merge falls on a later day (the Dev section already notes this).

Review-only principles: 1 ok, 2 n/a, 3 n/a (no disabled checks), 4 n/a, 5 ok (create failure path unchanged; no new rescue), 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 ok (no new way to see or act on content), 11 ok (system spec in `across_viewports`; markup removed only), 12 ok

## QA
History: round 1 (this one), 2026-12-16, head 84b24c9 (QA test-only commit on top of dev head 12515d4).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Flag on: no Participants/Emails/invite text; trip saves with spots | pass | `spec/requests/trips_spec.rb` "new shows no Emails field or invite text when trip_form_without_emails is on"; `spec/system/trips_spec.rb` "creates a trip with dates and a spot, with no participants field" (across_viewports) and the `e2e/journeys.spec.ts` trips journey, both green in CI on 84b24c9 (they can't run here because there's no browser). QA added: "re-renders a rejected trip without the Emails field and stores nothing", "shows no Emails field in the iOS app variant" |
| 2 | Flag on: stray `trip[emails]` ignored, nothing stored or sent | pass | request "ignores trip[emails] when trip_form_without_emails is on: ..." (asserts redirect, notice, spots, TripEmail 0, no job/user/membership/push/mail); controller "does not create trip emails when trip_form_without_emails is on". QA added: "silently ignores an invalid address list: trip created, no alert, nothing stored" |
| 3 | Flag off: old form and storage, still no invites | pass | request "with trip_form_without_emails off" context (moved examples unchanged, plus "new shows the Emails field..."); controller flag-off context. QA added an un-stubbed real-env check: `FEATURE_TRIP_FORM_WITHOUT_EMAILS=admins` -> "keeps the field and stores valid addresses for a member outside the stage" |
| 4 | Existing trip_emails rows untouched: list, show, delete | pass | request "destroys a trip that has invited emails"; "lists a trip that already has stored emails, with the flag on" |
| 5 | Guards: guest, EULA, no N+1 | pass | "redirects a guest posting a trip to sign in, creating nothing", "new sends a user without terms to the EULA page" (redirects to `/` with the terms alert; there is no separate terms page), `spec/requests/trips_query_growth_spec.rb` green |
| 6 | Empty state without "invite" when flag on, unchanged when off | pass | "empty state does not mention inviting when trip_form_without_emails is on" and "empty state reads as today when ... off". QA added: "shows the new empty state to an admin and the old one to a member" (admins stage) |

How I checked the tests:
- QA tests were added to `spec/requests/trips_spec.rb` in two blocks: "trip_form_without_emails at the admins stage" (3 examples) and "trip_form_without_emails on: edge cases" (3 examples). Commit 84b24c9, test-only.
- I ran the new examples with the app files reverted to origin/main: 4 of 6 fail, as expected. The other 2 are guards that pass on main by design: the member keeps the field, and an invalid list stores nothing.
- Mutant check: I removed `current_user` from the controller's flag call, and "hides the field from an admin and ignores the addresses they post" fails. So the flag is keyed on the signed-in angler. The dev's stubbed specs (`with(:trip_form_without_emails, anything)`) did not catch this mutant.
- Mental mutants: flipping `unless` in the controller or a view, or dropping the guard, makes the flag-on and flag-off examples fail.
- `config/mutation.yml` is untouched. Its trips entry targets `app/models/trip.rb`, which this PR does not change, so no mutation run is needed. The "invites nobody" killer is still in `spec/requests/trips_spec.rb`.
- SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: 57 examples, 0 failures each. The specs use fixed date strings and no wall-clock data.
- Flag: on is the test default. Off was checked by the stubs and by the real `admins` env stage.
- The app was not run in a browser here (no browser). The UI is proven by the request specs' HTML assertions plus CI's RSpec (system) at both viewports and the Playwright journey.
- iOS: `ios: false`. The `:app` variant was covered by a request example.

Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` (2083 examples, 0 failures; the 63 pending are Azurite storage specs skipped in this environment), and the card's specs under the four clocks. CI gate on 84b24c9: success (RSpec, RSpec (system), Playwright e2e, Tests accompany code, Changed JS lines all success). I pushed a test-only commit, so risk needs re-scoring on 84b24c9.

Verdict: pass

## Visual
Round 2 (catch-up head 64a87d0 vs main 7b5335b; restored by the orchestrator from the visual-reviewer's report after the resolver's card edit cut it): Verdict: pass. Flag off 22/22 match main (two runs); flag on: the same 3 intended diffs both runs (/trips/new desktop+mobile without Participants/Emails/invite text, /trips empty state mobile new sentence; desktop checked by eye). No horizontal scroll; Save/Cancel clear of bottom nav. Pre-existing on main: oversized light plus icon on Create Your First Trip. Screenshots /mnt/project-files/tech-debt-2026-12-16/S2F-070/round2/.
Round 1 (below):
History: round 1 (this one), 2026-12-16, head 84b24c9 vs origin/main 4f35754.

Covered: the default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`) plus `/trips/new`, at desktop (Desktop Chrome) and mobile (Pixel 7). There were 22 captures per run. Scratch DB `spot2fish_visual_s2f070visual`, port 3071. The dev-login angler has no trips, so `/trips` shows the empty state.
- Flag on (`FEATURE_TRIP_FORM_WITHOUT_EMAILS=on`), compared twice against the main baseline. Both runs gave the same 3 diffs and 19 passed.
- Flag off (env unset, as in production today): 22/22 match main.

Differences (flag on):
- `/trips/new` desktop and mobile: **intended** (criterion 1). The "Participants" heading, the Emails textarea and the "will receive an invite" text are gone. Save/Cancel move up under "Add Spot", and the card gets shorter. There's no gap, overlap or orphaned spacing, and Save stays filled and Cancel stays text style. Files: `diff-trips-new-{desktop,mobile}-{expected,actual,diff}.png`.
- `/trips` mobile: **intended** (criterion 6). The empty-state sentence now reads "Group your spots into a trip: set the dates and pin the spots." It's two lines instead of three, and the card is shorter. The icon, title and button are unchanged. Files: `diff-trips-mobile-{expected,actual,diff}.png`.
- `/trips` desktop: **intended** (criterion 6). The same sentence change fell under the 1% threshold, so it is not reported as a diff. I checked it by eye in `branch-flag-on-trips-desktop-full.png` against `main-baseline-trips-desktop.png`: one centred line, no layout change.
- Noise: none. Both flag-on runs were identical.

Other checks on the card's pages:
- No horizontal scroll at either viewport, flag on or off.
- On mobile `/trips/new`, the fixed bottom nav covers part of the form in full-page captures, on main as well as here. That is how a full-page capture draws fixed elements. Scrolled to the bottom in a real viewport, Add Spot, Save and Cancel are all clear of the nav (`branch-flag-on-trips-new-mobile-scrolled-bottom.png`).
- With the flag on there is no `#trip_emails` and no invite text. With it off, the field and the old empty-state sentence show as on main.
- Pre-existing, not this card: the `add_circle` icon in "Create Your First Trip" renders oversized and light grey inside the filled button. It is identical on main.

Screenshots: /mnt/project-files/tech-debt-2026-12-16/S2F-070/

Verdict: pass

## Risk
History: round 1, head 84b24c9: auto_merge/low, 100% 1/1, CI gate success · round 2, head 64a87d0: auto_merge/low, 100% 1/1, CI gate success · round 3 (this one), head 6a667cc.

Verdict: auto_merge
- Tier: low. Structural points 12 (size only: 9 files, 317 lines). No hard stops, no gate_integrity, no schema, no privacy or AI path.
- Changed-line coverage 100.0% (1/1 executable line), tier needs 80%.
- Local `bin/rspec` without system specs (no browser in this session): 4843 examples, 0 failures, 63 pending (Azurite storage specs). System specs rely on CI.
- CI gate on 6a667cc: completed, success (all check runs success or skipped, none failed).
- Sanity check: flag defaults off outside test, no spec deleted, config/mutation.yml untouched; merge from main brought records only.

Gaps: none.

## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/324 (branch `card/S2F-070-trip-form-no-emails-field`, from origin/main 4f35754). Assigned to scottmascio2115. The review request returned 422 because Scott is the PR author.
- Quick checks passed (2026-12-16): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` (ok), `bin/risk-score --base origin/main` (auto_merge, tier low, changed-line coverage 100%, no gate_integrity), `bin/app-map --check`, flag registry specs (`spec/agent_loop/flag_registry_spec.rb`, `flag_rollout_spec.rb`). New and moved specs passed with SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (48 examples, 0 failures each).
- CI gate: green on head 12515d4 (2026-12-16). The Playwright e2e trips journey, RSpec (system), RSpec, Tests accompany code and changed-lines checks are all green.
- Red first (commit 9b15788, before any code change):
  - `bin/rspec spec/requests/trips_spec.rb:75` "new shows no Emails field or invite text when trip_form_without_emails is on" -> `expected "<!DOCTYPE html>..." not to include "trip_emails"`
  - `bin/rspec spec/requests/trips_spec.rb:106` "ignores trip[emails] when trip_form_without_emails is on: ..." -> `Failure/Error: expect(TripEmail.count).to eq(0) expected: 0`
  - `bin/rspec spec/requests/trips_spec.rb:53` "empty state does not mention inviting when trip_form_without_emails is on" -> `expected "<!DOCTYPE html>..." to include "Group your spots into a trip: set the dates and pin the spots."`
  - `bin/rspec spec/controllers/trips_controller_spec.rb:175` "does not create trip emails when trip_form_without_emails is on" -> `Failure/Error: expect(TripEmail.count).to eq(0) expected: 0`
  - `spec/system/trips_spec.rb` "creates a trip with dates and a spot, with no participants field" and the `e2e/journeys.spec.ts` trips journey (`#trip_emails` count 0, `stored_emails: []`) could not run here (no browser). They fail without the change because the field is rendered and the journey's backdoor would see the stored address. CI runs them.
  - The flag-off examples are existing specs moved unchanged as guards. They pass before and after the change, as the card expects.
- bin/e2e: not run locally (no browser in this session). CI `Playwright e2e` is green on 12515d4, and that run includes the updated trips journey.
- Files: `app/controllers/trips_controller.rb`, `app/views/trips/_form.html.erb`, `app/views/trips/_empty_state.html.erb`, `docs/feature_flags.yml` (one entry appended after `spot_patterns`, `added: "2026-12-16"`, correct this if the merge falls on a later day), `docs/app_map.yml` (trips summary), `spec/requests/trips_spec.rb`, `spec/controllers/trips_controller_spec.rb`, `spec/system/trips_spec.rb`, `e2e/journeys.spec.ts`.
- For the reviewer:
  - The empty state uses `unless FeatureFlag.enabled? ... else`, the shape the card asks for, with today's sentence in the flag-off branch first. erb_lint accepts it.
  - The long request example name is split with `\` string continuation to satisfy Layout/LineLength. The full description is unchanged.
  - Extra request examples were added beyond the Verify lines: a guest POST is refused and creates nothing, and a trip with existing `trip_emails` rows still lists and shows with the flag on.
  - The EULA guard redirects to `/` with "Please agree to terms and conditions.", as ApplicationController does today. There is no separate terms page.

## Review
History: round 1: approve at 12515d4 (base 4f35754), no findings; full notes below. Round 2: approve at 64a87d0, diff identity same vs 4f35754..84b24c9, CI gate success. Round 3: this one.

Diff identity: same. `git diff 7b5335be787e27fd734b0cd2172b71107d12959e 64a87d05bdbb113736ab0b9b9dd973b0efcde44b` and `git diff 1abbbe6827bebc1304b9d1f3b029b73ededfdd97 6a667cc2338a4c524e17cabc4f19bf60b8d4ba97` are identical, ignoring `index` lines (1abbbe6 = merge-base with origin/main; catch-up onto a records-only main commit). CI gate: success on 6a667cc. The earlier verdict stands.

Verdict: approve

Findings: none.

Round 1 notes (reviewed 4f35754..12515d4):

Reviewed `git diff 4f3575419b36f56c66db866f6c013f8a1d10b280 12515d4159ddac838833cea5201c1c1981c14709` (merge-base = origin/main 4f35754, head 12515d4). CI gate: success on 12515d4 (RSpec, RSpec (system), Playwright e2e, Tests accompany code, RuboCop, ERB lint, Brakeman all success).

Round 1 verdict: approve, no findings.

Checked:
- Criteria 1-6 each have the named test, and the flag-on tests fail without the change (field rendered and `trip_emails` rows written on main). Criterion 1: request, system spec (inside `across_viewports`), journey. Criterion 2: request plus controller (`valid_params` carries `emails`). Criterion 3: the existing examples were moved unchanged into a flag-off context that stubs only `:trip_form_without_emails` (`and_call_original` for other flags), and the "new shows the Emails field" example was added. Criterion 4: "destroys a trip that has invited emails" was kept, plus a new list/show example. Criterion 5: the guest POST and EULA examples were added; `trips_query_growth_spec` is untouched and green. Criterion 6: both empty-state branches are tested.
- No test was deleted, skipped or loosened. The "invites nobody" example still lives in `spec/requests/trips_spec.rb`, so the `config/mutation.yml` entry for `#trip_summary_kickoff_worker` still has a killer. `config/mutation.yml` was not touched.
- The code follows the design decisions exactly. The controller guard is one line. `trip_params`, `add_emails_to_trip`, Trip, the jobs and the mailer were not edited. The form and empty-state markup were kept verbatim in the flag-off branch. The flag entry was appended after `spot_patterns` with only allowed fields (no `stage`/`killed`). The `app_map.yml` trips summary uses the card's wording and adds no files. The flag defaults to off outside test (`lib/feature_flag.rb`), and no env var is set anywhere.
- Auth: `authenticate_user!` and `ensure_eula!` are still in place, with nothing skipped. There is no new route, host, env read or logging. No N+1: the flag read is a single env read per request.
- TDD: 9b15788 (tests only) comes before 0b3c685 (code). `## Dev` has Red first lines. The system and e2e tests could not be run red locally; the Dev section explains why they fail without the change, and CI ran them green after the change.
- Commit messages and PR text contain no personal details.

Optional:
- `docs/feature_flags.yml` `added: "2026-12-16"`: correct it to the merge date if the merge falls on a later day (the Dev section already notes this).

Review-only principles: 1 ok, 2 n/a, 3 n/a (no disabled checks), 4 n/a, 5 ok (create failure path unchanged; no new rescue), 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 ok (no new way to see or act on content), 11 ok (system spec in `across_viewports`; markup removed only), 12 ok

## QA
History: round 1 (this one), 2026-12-16, head 84b24c9 (QA test-only commit on top of dev head 12515d4).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Flag on: no Participants/Emails/invite text; trip saves with spots | pass | `spec/requests/trips_spec.rb` "new shows no Emails field or invite text when trip_form_without_emails is on"; `spec/system/trips_spec.rb` "creates a trip with dates and a spot, with no participants field" (across_viewports) and the `e2e/journeys.spec.ts` trips journey, both green in CI on 84b24c9 (they can't run here because there's no browser). QA added: "re-renders a rejected trip without the Emails field and stores nothing", "shows no Emails field in the iOS app variant" |
| 2 | Flag on: stray `trip[emails]` ignored, nothing stored or sent | pass | request "ignores trip[emails] when trip_form_without_emails is on: ..." (asserts redirect, notice, spots, TripEmail 0, no job/user/membership/push/mail); controller "does not create trip emails when trip_form_without_emails is on". QA added: "silently ignores an invalid address list: trip created, no alert, nothing stored" |
| 3 | Flag off: old form and storage, still no invites | pass | request "with trip_form_without_emails off" context (moved examples unchanged, plus "new shows the Emails field..."); controller flag-off context. QA added an un-stubbed real-env check: `FEATURE_TRIP_FORM_WITHOUT_EMAILS=admins` -> "keeps the field and stores valid addresses for a member outside the stage" |
| 4 | Existing trip_emails rows untouched: list, show, delete | pass | request "destroys a trip that has invited emails"; "lists a trip that already has stored emails, with the flag on" |
| 5 | Guards: guest, EULA, no N+1 | pass | "redirects a guest posting a trip to sign in, creating nothing", "new sends a user without terms to the EULA page" (redirects to `/` with the terms alert; there is no separate terms page), `spec/requests/trips_query_growth_spec.rb` green |
| 6 | Empty state without "invite" when flag on, unchanged when off | pass | "empty state does not mention inviting when trip_form_without_emails is on" and "empty state reads as today when ... off". QA added: "shows the new empty state to an admin and the old one to a member" (admins stage) |

How I checked the tests:
- QA tests were added to `spec/requests/trips_spec.rb` in two blocks: "trip_form_without_emails at the admins stage" (3 examples) and "trip_form_without_emails on: edge cases" (3 examples). Commit 84b24c9, test-only.
- I ran the new examples with the app files reverted to origin/main: 4 of 6 fail, as expected. The other 2 are guards that pass on main by design: the member keeps the field, and an invalid list stores nothing.
- Mutant check: I removed `current_user` from the controller's flag call, and "hides the field from an admin and ignores the addresses they post" fails. So the flag is keyed on the signed-in angler. The dev's stubbed specs (`with(:trip_form_without_emails, anything)`) did not catch this mutant.
- Mental mutants: flipping `unless` in the controller or a view, or dropping the guard, makes the flag-on and flag-off examples fail.
- `config/mutation.yml` is untouched. Its trips entry targets `app/models/trip.rb`, which this PR does not change, so no mutation run is needed. The "invites nobody" killer is still in `spec/requests/trips_spec.rb`.
- SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: 57 examples, 0 failures each. The specs use fixed date strings and no wall-clock data.
- Flag: on is the test default. Off was checked by the stubs and by the real `admins` env stage.
- The app was not run in a browser here (no browser). The UI is proven by the request specs' HTML assertions plus CI's RSpec (system) at both viewports and the Playwright journey.
- iOS: `ios: false`. The `:app` variant was covered by a request example.

Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` (2083 examples, 0 failures; the 63 pending are Azurite storage specs skipped in this environment), and the card's specs under the four clocks. CI gate on 84b24c9: success (RSpec, RSpec (system), Playwright e2e, Tests accompany code, Changed JS lines all success). I pushed a test-only commit, so risk needs re-scoring on 84b24c9.

Verdict: pass

## Visual
Round 2 (catch-up head 64a87d0 vs main 7b5335b; restored by the orchestrator from the visual-reviewer's report after the resolver's card edit cut it): Verdict: pass. Flag off 22/22 match main (two runs); flag on: the same 3 intended diffs both runs (/trips/new desktop+mobile without Participants/Emails/invite text, /trips empty state mobile new sentence; desktop checked by eye). No horizontal scroll; Save/Cancel clear of bottom nav. Pre-existing on main: oversized light plus icon on Create Your First Trip. Screenshots /mnt/project-files/tech-debt-2026-12-16/S2F-070/round2/.
Round 1 (below):
History: round 1 (this one), 2026-12-16, head 84b24c9 vs origin/main 4f35754.

Covered: the default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`) plus `/trips/new`, at desktop (Desktop Chrome) and mobile (Pixel 7). There were 22 captures per run. Scratch DB `spot2fish_visual_s2f070visual`, port 3071. The dev-login angler has no trips, so `/trips` shows the empty state.
- Flag on (`FEATURE_TRIP_FORM_WITHOUT_EMAILS=on`), compared twice against the main baseline. Both runs gave the same 3 diffs and 19 passed.
- Flag off (env unset, as in production today): 22/22 match main.

Differences (flag on):
- `/trips/new` desktop and mobile: **intended** (criterion 1). The "Participants" heading, the Emails textarea and the "will receive an invite" text are gone. Save/Cancel move up under "Add Spot", and the card gets shorter. There's no gap, overlap or orphaned spacing, and Save stays filled and Cancel stays text style. Files: `diff-trips-new-{desktop,mobile}-{expected,actual,diff}.png`.
- `/trips` mobile: **intended** (criterion 6). The empty-state sentence now reads "Group your spots into a trip: set the dates and pin the spots." It's two lines instead of three, and the card is shorter. The icon, title and button are unchanged. Files: `diff-trips-mobile-{expected,actual,diff}.png`.
- `/trips` desktop: **intended** (criterion 6). The same sentence change fell under the 1% threshold, so it is not reported as a diff. I checked it by eye in `branch-flag-on-trips-desktop-full.png` against `main-baseline-trips-desktop.png`: one centred line, no layout change.
- Noise: none. Both flag-on runs were identical.

Other checks on the card's pages:
- No horizontal scroll at either viewport, flag on or off.
- On mobile `/trips/new`, the fixed bottom nav covers part of the form in full-page captures, on main as well as here. That is how a full-page capture draws fixed elements. Scrolled to the bottom in a real viewport, Add Spot, Save and Cancel are all clear of the nav (`branch-flag-on-trips-new-mobile-scrolled-bottom.png`).
- With the flag on there is no `#trip_emails` and no invite text. With it off, the field and the old empty-state sentence show as on main.
- Pre-existing, not this card: the `add_circle` icon in "Create Your First Trip" renders oversized and light grey inside the filled button. It is identical on main.

Screenshots: /mnt/project-files/tech-debt-2026-12-16/S2F-070/

Verdict: pass

## Risk
History: round 1 (this one), head 84b24c9.

Verdict: auto_merge
- Tier: low. Structural points 12 (size only: 9 files, 317 lines). No hard stops, no gate_integrity, no schema, no privacy or AI path.
- Changed-line coverage 100.0% (1/1 executable line), tier needs 80%.
- Local `bin/rspec` without system specs (no browser in this session): 4792 examples, 0 failures, 63 pending (Azurite storage specs). System specs rely on CI.
- CI gate on 84b24c9: completed, success (27 check runs, none failed).
- Sanity check: flag defaults off outside test, no env var set, no spec deleted, config/mutation.yml untouched.

Gaps: none.

## Privacy
Round 2 (catch-up head 64a87d0, 7b5335b..64a87d0): 0 findings (0/0/0); same scope, param scoping unchanged, data collection reduced.
Round 1: Privacy audit: PR 324, 4f35754..84b24c9 · 0 findings (0/0/0). The change reduces personal-data collection: with `trip_form_without_emails` on, typed addresses are no longer stored in `trip_emails`. No new routes, raw coordinates, param trust or user-data output. Notes (not findings): flag off keeps today's storage; existing `trip_emails` rows stay (no purge).

## Conflicts
History: round 2 (this one), 2026-12-17: merged origin/main 1abbbe6 (#328, records only) into the branch · round 1, 2026-12-17: merged origin/main (PR 318, S2F-062), no conflicts, resolved, catch-up not clean (main touched e2e/journeys.spec.ts), CI gate green on 64a87d0.

- Conflicted files: none. Main changed only records since the old base (`work/cards/S2F-062-spot-patterns-admin-metric.md`, `work/decisions.md`, `work/releases/2026-12-17.md`, `work/triage/2026-12-17-sentry.json`); none is in the card's diff. No schema, migration, view or JS change.
- Quick check on the merge: `bin/rspec` spec/requests/trips_spec.rb, spec/controllers/trips_controller_spec.rb, spec/requests/trips_query_growth_spec.rb: 57 examples, 0 failures. `bin/verify --fast` passed. `bin/lint` not needed.
- Merge commit 6a667cc pushed (no force). CI gate on 6a667cc: completed, success.
- Catch-up: clean. old base 7b5335b, old head 64a87d0, new main 1abbbe6, new head 6a667cc. `bin/catch-up-check` (from /home/user/wt/agents): "Catch-up: clean".

Verdict: resolved

## Release
- 2026-12-17 releaser: squash-merged PR 324 at head 6a667cc, merge commit 1092037b7477f65cc1971ff9033c41e597627b87. Previous release: v200 (config change FEATURE_SPOT_PATTERNS, 04:44Z) running commit 1abbbe6827bebc1304b9d1f3b029b73ededfdd97 (last code release v197 S2F-062). Checks re-run: hard_stops [], CI gate success on 6a667cc (05:13Z), slot free (05:22Z), PR mergeable and up to date, no release freeze. touches_schema false. Flag trip_form_without_emails off in production. Watch: release-watcher next. Note: docs/feature_flags.yml says added "2026-12-16", merged 2026-12-17 (cosmetic).

## Release
- Merge: 1092037b7477f65cc1971ff9033c41e597627b87 (PR #324). Heroku release v201 (previous v200, 1abbbe68), live 2026-12-17T05:26:20Z.
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49983717238 (Post-deploy gate, started by Heroku's deployment_status): success.
- Sentry watch (since 05:26:20Z, 05:26 to 05:56Z): healthy (window 1: 6 checks, window 3: 5 checks, both with --since SINCE, no new issues, no regression). One middle window hit the shell timeout without output; the last window covers the full period from SINCE. monitor.yml latest run 2026-12-16, success, before SINCE.
- Flag trip_form_without_emails is off in production: the deployed code is dark. Nothing undone, no fix idea.
- Status: released
