---
id: S2F-172
title: Anglers with older shared catches are asked once to check what they share
status: released
idea: I-021
branch: card/S2F-172-ask-anglers-to-recheck-shared-catches
depends_on: []
touches_schema: true
ios: false
flag: share_recheck_note
hard_stop: []
overlaps: [S2F-160, S2F-161, S2F-162, S2F-155]   # shared files only: routes.rb, feature_flags.yml, app_map.yml, route sweeps, journeys, backdoor commands
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, frontend, feed, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/high
pr: 431
---

## Why
Until S2F-166 (Heroku v268, live 2026-12-22 10:52:54Z), unticking "Share this catch with your crew"
on a catch's edit form did nothing: the app said the catch was updated and it stayed public. Some
catches people tried to hide are still public, and nothing records which. Scott said yes on
2026-12-22 (19:22Z) to asking anglers to re-check what they share, in the app, not by email.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Given I have a catch logged before the fix that is still shared, when I open my feed or my logbook, on the web or in the iOS app, a note with the exact text below sits above the posts or the catches. It is there again on every fresh load of the "All" feed and of the logbook until I dismiss it or no longer share a catch from before the fix. It is not on filtered feed views, in pages loaded by scrolling, or on later logbook pages. A page showing the note has no serious accessibility violation, in the light or the dark theme, on a phone or a desktop.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch check: the note leads to my shared catches, one tap makes one private, dismissing lasts" (desktop and mobile); `e2e/gates/accessibility.spec.ts` "the share re-check note has no serious accessibility violations" (each theme, `/feed` and `/catches`, both viewports) · integration: `spec/requests/share_recheck_note_spec.rb` "shows the note with its exact text", "shows it in the logbook", "shows it to the iOS app", "keeps it on the next load", "leaves it out of filtered and paged requests" · unit: `spec/services/share_recheck_spec.rb` "is due while a catch from before the fix is public"
2. Anglers it cannot concern never see it, and it costs them nothing lasting: an account created after the fix causes no extra query; an older account with no shared catch from before the fix causes one lookup and one write on its first load of either page, then none. A shared catch counts whether or not it looks edited.
   Verify: integration: `spec/requests/share_recheck_note_spec.rb` "adds no query for an account created after the fix", "looks once for an older account with nothing shared, then never again", "adds no query after a dismissal" · unit: `spec/services/share_recheck_spec.rb` "counts a catch whose updated_at never moved", "ignores catches logged after the fix"
3. "Check my shared catches" opens a list of all my public catches, newest first, and nobody else's. "Make private" on a row makes that catch private at once: the row says "Private now", a follower no longer sees the catch in the feed or by its address, and it gives up any Trophy Case record. With nothing shared, the page says so.
   Verify: e2e: the journey in criterion 1 (checks as the follower too) · integration: `spec/requests/shared_catches_spec.rb` "lists only my public catches", "makes a catch private", "makes an old catch private even if it no longer passes validation", "hands on its trophy", "says when nothing is shared", "does not query per row"
4. When I tap "Dismiss", the note goes away without a page reload and keyboard focus moves to the list below it. It stays away from both pages, on every device I sign in on, from the next load.
   Verify: e2e: the journey in criterion 1 (dismisses, reloads, then signs in from a second browser context) · integration: `spec/requests/shared_catches_spec.rb` "remembers the dismissal on the account"
5. Refusals: another angler's catch id answers like one that does not exist and that catch stays public; signed-out visitors go to sign-in. With the flag off there is no note, no lookup and no list page, but "Make private" and "Dismiss" on a page already open still work.
   Verify: integration: `spec/requests/shared_catches_spec.rb` "refuses another angler's catch", "sends signed-out visitors to sign in", "hides the list with the flag off", "still makes a catch private with the flag off", "goes to the logbook, not the hidden list, with the flag off" and `spec/requests/share_recheck_note_spec.rb` "does nothing with the flag off"
6. The migration only adds one empty column, changes no existing row, can be rolled back and can be run twice.
   Verify: unit: `spec/migrations/add_share_recheck_done_at_to_users_spec.rb` (same examples as `add_trip_forecast_seen_at_to_users_spec.rb`)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

**Exact text**
- Note, icon `info`, title: `Please check which catches you share`
- Note, body: `Until December 22, 2026, unticking "Share this catch with your crew" on a catch you had shared didn't work. We said the catch was updated, but other anglers could still see it. That was our bug. It's fixed, but we can't tell which catches it affected, so please check yours. We're sorry.`
- Note, buttons: `Check my shared catches` (filled link), `Dismiss` (`m3-btn m3-btn--tonal`)
- List page, heading: `Your shared catches`
- List page, intro: `Other anglers can see these catches. Choose "Make private" for any you want to keep to yourself. A private catch can't hold a Trophy Case record.`
- List page, row: species (links to the catch), date, and weight/length when logged; button `Make private` with the accessible name `Make private: <species>, <date>`. Afterwards the button's place says `Private now`.
- List page, nothing shared: `You're not sharing any catches right now.`
- List page, link at the top: `Go to my catches` (the logbook; the note can be opened from either page)

**Who sees it**
- Anyone with at least one catch that is public now and was created before `ShareRecheck::FIXED_AT = Time.utc(2026, 12, 22, 11, 0)` (the release went live 10:52:54Z; the few extra minutes cover the restart). Catches under review count.
- Do not narrow it to edited catches. `updated_at` misses the very people we want: unticking the box and changing nothing else saved no change, so `updated_at` never moved (checked 2026-12-22 against `Catch#update!` with the form's values; it moved only when blank text fields turned from NULL into ""). It also moves for unrelated reasons, such as attaching a photo.

**Remembering it**
- One nullable column, `users.share_recheck_done_at` (datetime, no default, no index, no backfill), meaning "nothing more to tell this angler". Copy the pattern of `20261218100000_add_trip_forecast_seen_at_to_users.rb` (`with_lock_retries`, `disable_ddl_transaction!`, `if_not_exists`). Nothing existing fits: `abraham_histories` belongs to the tour, the welcome-back card counts as seen once shown, and a cookie does not follow the account.
- No backfill flagging affected users in the migration: `script/upgrade_path/sql_audit.rb` fails writes to `users`, and loosening it is a gate change.
- `app/services/share_recheck.rb`, `due?`: false without a query when `share_recheck_done_at` is set or the account was created at or after `FIXED_AT`; otherwise one `exists?` on the angler's public catches from before it. If there are none, write the column with `update_column` (no `updated_at` bump) and return false. This is safe for good: an old catch can only become public again by the angler's own choice.

**Where**
- Two pages: the "All" feed (the page after sign-in, the signed-in home page and the iOS app's Feed tab) and the first page of the logbook (`catches#index`), for anglers who stay signed in and go straight there. Nowhere else.
- One new helper, `app/helpers/share_recheck_helper.rb`, `share_recheck_due?`: false on a paged request (`:page`) or a Turbo frame request; then the flag; then `ShareRecheck#due?`. One partial, `shared/_share_recheck_note`, with one local, the focus target. `feed/index.html.erb` renders it when `feed_type == 'all'`, above the welcome-back card, with `#feed_items`. `catches/index.html.erb` renders it above the list with `#catches`.
- Do not touch `FeedController` or `CatchesController`: each is at RuboCop's 100-line class limit, and PR 415 rewrites parts of the second. No open PR edits either view. The note never touches the feed's seed, anchor, sources or items, and `welcome_back` is unchanged.

**What the buttons do**
- New `SharedCatchesController`: `GET /shared_catches` (list), `PATCH /shared_catches/:id` (make private), `DELETE /shared_catches/note` (dismiss). Only the list checks the flag; off, it raises `ActiveRecord::RecordNotFound`, handled as everywhere else.
- Make private: find through `current_user.catches`, set `public` to false itself (never from params), `save!(validate: false)` so an old catch that fails a newer validation can still be hidden. Callbacks still run, so the trophy is re-awarded. Repeating it is harmless. No confirm dialog: the edit form can share it again.
- Turbo replaces only that row, and the "Private now" text takes focus (`tabindex="-1" autofocus`). No snackbar per tap: they pile up over the buttons (I-026). Plain HTML redirects back to the list, or to `catches_path` when the flag is off for the angler.
- Dismiss: a `button_to` form whose `turbo:submit-end` calls the existing `dismissible#close` with the page's focus target; the action answers a Turbo request with `head :no_content`, plain HTML with a redirect back, or to the feed. If saving fails, the note comes back on the next load.
- Opening the list does not dismiss the note: someone may leave halfway.
- The list is not paged (rows would shift as catches go private); rows are text only, with `includes(:fish)`.

**Looks**
- No new CSS and no change to the stylesheet budget. The note uses `m3-next-step`, a `<section>` labelled by its title; the list uses `card`, `m3-spot-card__meta`, `m3-btn` and Bootstrap utilities. `info` is already in the icon font.

**Flag and rollout**
- `share_recheck_note`, class `ui`, starts off, `metric: none yet; /admin count of anglers still to be told (its own card), required before the note is removed`. The flag gives an instant off switch; S2F-166's `flag: none` exception does not apply, because this is new UI, not the privacy fix.
- Quickest route by the house rules: start `flag-rollout` as soon as the release watch is healthy, then admins 2 h, 25% 24 h, everyone. That is a little over a day after release, plus reviews and watches. No stage is skipped.
- The registry summary starts with `Temporary, remove do not retire:` and names the removal date below, because `bin/flag cleanup` will suggest "retire" (keep the feature) after 3 days.

**Judge's rulings (gate 1)**
- Judge: one PR. The list page alone is reachable from nowhere, and the note alone leads nowhere: the logbook shows no sign of which catches are shared. Splitting would only delay a privacy notice. If it grows past these six criteria, stop and send it back.
- Judge: the migration is right as designed: one empty, nullable column that the old release ignores. "Dismiss" has to follow the account, so a cookie will not do.
- Judge: the text is shorter than the draft for phones, and it owns the fault plainly. It is fixed. A change of wording comes back to the judge.
- Judge: the strategy asks for a number on `/admin`. It is its own small card, as with earlier flags: how many anglers still share a catch from before the fix and have no `share_recheck_done_at`. That is worked out from stored data, so nothing is lost if it ships later, and it does not hold up the rollout. It must be live before the note is removed, because it says whether removal is safe.
- Judge: Scott's yes was to asking anglers, not to this text. The orchestrator shows him the exact note before the flag goes past admins.

**Judge's rulings (after QA round 1)**
- Judge: `Dismiss` is `m3-btn--tonal`, not a text button. The text button was the card's mistake: axe measured 3.95:1 and 3.77:1 where 4.5:1 is needed. On this note the tonal button has the note's own colours, so it still reads as the quieter of the two. No new CSS. `share_recheck_note_spec.rb` pins the new class.
- Judge: the axe check is a test of its own in `e2e/gates/accessibility.spec.ts`, one per theme, with its own angler made by the `old_shared_catch` backdoor. It asserts that the note is visible before running axe, so it cannot pass on a page without it. Leave the shared gates world alone (other gates measure it), and add nothing to `EXCLUSIONS`. Show it red with the text button first.
- Judge: reviewer's optional 1 is taken. With the flag off, plain-HTML "Make private" goes to `catches_path`, so hiding a catch never ends in "Record not found". The Turbo answer does not change.
- Judge: reviewer's optional 2 stays as decided: a dismissal that fails to save brings the note back on the next load.

## Out of scope
- The `/admin` count (its own card, above).
- Making any catch private for the angler, email or push, and any change to production data.
- A permanent "shared catches" page or a link to it from the logbook.
- DEFERRED, removal: 60 days after the flag reaches everyone, and not before 2027-02-22, one card deletes the note, helper, service, controller, routes, views, specs and flag entry. A later card drops `users.share_recheck_done_at` (`hard_stop: [user_data_deletion]`). Anglers who first return after that are not told.

## Notes for the developer
- Copy from: `feed/_welcome_back.html.erb`, `feed_welcome_back_spec.rb`, `trip_forecast_seen_at` (migration and spec).
- The new GET route needs entries in `e2e/route_coverage.yml`, `native_variant_sweep_spec.rb` and any other route sweep that asks. Add new files to `docs/app_map.yml` (catches for the list, the helper, the service and the note).
- The journey needs a backdoor command that creates an account and a shared catch with `created_at` before `FIXED_AT`. Set both dates explicitly in specs; never rely on today's date.
- Migration first: it runs in the release phase, before the new code serves. No open PR carried a migration on 2026-12-22; check again. `20261221120000` is main's newest version.
- Invariants: owner-scoped lookups only; no spot names or coordinates on the note or list; feed seed/anchor unchanged; no N+1 (prosopite); `ensure_eula!` stays on. No Skipper use. No Swift: `/shared_catches` opens as a normal screen in the app.

## Privacy
Verdict: pass, 0 findings (privacy-auditor, 2026-12-22, `d7f2b7eb..dcdea4a2`, by reading the code).
- The list and "Make private" are scoped to the signed-in angler; only the id is read from the request.
- The page names no spot, place or coordinate, and `share_recheck_done_at` reaches no payload, view or log.
- "Make private" leaves no public copy: feed, trophy and the catch's own address all close.
- Existing behaviour, not from this card: a saved photo link still opens (I-131); a public spot page can list the species for up to 5 minutes; trophy comments stay with the record.
- Later heads changed only the Dismiss button's class, the flag-off redirect and tests; the auditor has not re-run on them.

## Log
- 2026-12-22 refiner: created
- 2026-12-22 judge: approve (gate 1 round 1): 6 observable criteria with Verify paths, one PR, one additive migration, no hard stop. Changed by the judge: the note also shows in the logbook, through a helper instead of a concern; shorter text; the `/admin` count is a card of its own. No tests run by the judge
- 2026-12-22 developer: PR #431 opened, head dcdea4a2; quick checks green, CI gate still running at hand-off
- 2026-12-22 migration-guard: pass at dcdea4a2 (0 findings): one nullable column; round trip clean; previous release d7f2b7eb works on the new schema
- 2026-12-22 reviewer: approve (round 1) at dcdea4a2, 0 findings, 2 optional; CI gate success on that head; main has moved to 6410a451, catch-up needed
- 2026-12-22 qa: card-wrong (round 1) at dcdea4a2: criteria 1 to 6 pass; the "Dismiss" text button the card fixes has too little contrast on the note (3.95 light, 3.77 dark, needs 4.5), and the accessibility gate never shows the note
- 2026-12-22 judge: agrees with QA, card amended: `Dismiss` becomes `m3-btn--tonal`, an axe check of the note in both themes joins criterion 1, and with the flag off plain-HTML "Make private" goes to the logbook (criterion 5). Still six criteria. The new head needs a review of the change, QA on criteria 1, 4 and 5, and a green `CI gate`. No tests run by the judge
- 2026-12-22 developer: round 2 pushed, head 7cfb89f3: tonal "Dismiss", axe check of the note, flag-off redirect to the logbook; quick checks green, CI gate still running at hand-off, main not merged in
- 2026-12-22 reviewer: approve (round 2) at 7cfb89f3, 0 findings; axe test fails with the text button and without the note; CI gate success on that head; catch-up with main 6410a451 still needed
- 2026-12-22 qa: pass (round 2) at 7cfb89f3: criteria 1, 4 and 5 re-tested; "Dismiss" contrast 6.78 light, 5.71 dark; no visual breakage against main d7f2b7eb; catch-up with main (87f9f6b2) still needed
- 2026-12-22 conflict-resolver: PR 431 head `7cfb89f3` merged as `84b11940` into `card/S2F-168-171-172-164-batch` (head `0733542f`, on PR 434's `6f0b77eb`), no conflicts, no lines lost; quick checks and journeys pass, system specs left to CI; original branch untouched
- 2026-12-23 reviewer: approve in batch A (PR 437, head `aee1f63f`), 0 findings; this card's lines unchanged; `CI gate` green on that head
- 2026-12-23 qa: batch A pass at `aee1f63f` (PR 437), flag on and off
- 2026-12-23 conflict-resolver: batch A (PR 437) caught up with main `a290526f` (PR 438): head `a46a1e43`, no conflicts, no lines of ours changed; quick checks and journeys pass, trips included; catch-up not clean (`config/initializers/sentry.rb`, `spec/initializers/sentry_spec.rb`, `e2e/journeys.spec.ts`)
- 2026-12-23 reviewer: approve batch A's catch-up (PR 437, head `a46a1e43`, main `a290526f`), 0 findings; this card's lines unchanged; `CI gate` green on that head
- 2026-12-23 qa: batch A pass (round 2) at `a46a1e43` (PR 437, caught up with PR 438): flag on and off re-checked, and the personal-best chip after "Make private"
- 2026-12-23 risk-scorer: batch A (PR 437, head `a46a1e43`, main `a290526f`): auto_merge/high, changed lines 49/49, 0 gaps, no hard stop, `CI gate` success
- 2026-12-23 migration-guard: pass at `a46a1e43` (PR 437, main and production v278 `a290526f`), 0 findings; round trip clean; v278's non-browser specs pass on the new schema (3700 examples, 0 failures)
- 2026-12-23 conflict-resolver: main `98afacbf` merged as `fd56cd28` and pushed, no conflicts, our lines unchanged; quick checks, journeys and the note's accessibility test pass; catch-up not clean (`e2e/journeys.spec.ts` changed on both sides)
- 2026-12-23 reviewer: approve PR 431's catch-up (head `fd56cd28`, main `98afacbf`), 0 findings; card lines unchanged, strict diff identity no (`e2e/journeys.spec.ts` line positions); PR 400 and S2F-170 overlap probed; `CI gate` success on that head; QA and checks still due on it
- 2026-12-23 migration-guard: pass at `fd56cd28` (PR 431 alone, main and production v280 `98afacbf`), 0 findings; round trip clean; v280's non-browser specs pass on the new schema (3755 examples, 0 failures)
- 2026-12-23 risk-scorer: `fd56cd28` (PR 431 alone, main `98afacbf`): auto_merge/high, changed lines 34/34, 0 gaps, no hard stop, `CI gate` success
- 2026-12-23 qa: pass (round 3) at `fd56cd28` (PR 431 alone, main `98afacbf`): all six criteria, flag on and off; a catch with a photo, the personal-best chip and the trophy after "Make private"
- 2026-12-23 releaser: **not merged**. Every check passed on `fd56cd28` (06:29Z), but the Claude Code auto mode classifier denied the merge command ("Destructive or Unwanted Actions"); not retried another way. Rollback target when it merges, if nothing else deploys first: Heroku v280, commit `98afacbfd952eeb8bff8b1469f3c278a5ece1e79`
- 2026-12-23 release-watcher: **released** as v281 (06:33:47Z, `0ff5c11a`); post-deploy gate success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51267077041), Sentry healthy for 30 minutes, `/up/ready` ok, `/shared_catches` redirects a signed-out visitor to sign-in. Flag `share_recheck_note` left off
- 2026-12-24 orchestrator: Scott saw the note and decided against it (21:08Z). Flag admins -> off at 21:10:15Z (v301); it is not to be advanced again. Removal is I-173, replacing the deferred removal date above

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/431 (head 7cfb89f3cc8e5f5371d96222be990c8885f512e5, base d7f2b7eb; main not merged in yet, as asked)

**Round 2 (after QA round 1 and the judge's amendment, 2026-12-22):**
- QA finding (faint "Dismiss"): `Dismiss` is now `m3-btn m3-btn--tonal`, pinned in `share_recheck_note_spec.rb`. New axe test, one per theme, in `e2e/gates/accessibility.spec.ts`: own angler from `old_shared_catch`, `/feed` and `/catches`, note asserted visible first. Shared gates world and `EXCLUSIONS` untouched.
- Reviewer's optional 1: with the flag off, plain-HTML "Make private" goes to `catches_path`. The Turbo answer is unchanged.
- Reviewer's optional 2: left as the judge ruled.
- The note screenshots in `/mnt/project-files/share-recheck/` are retaken.

**Checks (2026-12-22, round 2 head):** `bin/verify --fast` pass (3131 examples, 0 failures, 63 pending); `bin/lint` pass; `bin/migration-guard` pass; brakeman 0 warnings; `bin/tests-accompany-code` pass; `bin/changed-lines-coverage --only ruby` 34/34 lines, 12/12 arms; bundle budget pass (application.css 20.8 of 21.0 kB, no CSS added); `bin/risk-score` auto_merge, tier high, no hard stop. The card's five spec files (46 examples) also pass at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day.
**CI gate:** still running at hand-off.
**`bin/e2e`, round 2:** 12 passed: the journey, the new note test (both themes, both viewports), the angler accessibility pages and page hygiene.
**Not run:** system specs (this machine's chromedriver 147 does not fit its Chrome 158), `bin/ci-upgrade-path`, the full suite. CI runs them.

**Red first** (commit 1, before any code):
- `bin/rspec spec/migrations/add_share_recheck_done_at_to_users_spec.rb`: LoadError on `require ... 20261222200000_add_share_recheck_done_at_to_users.rb`
- `bin/rspec spec/services/share_recheck_spec.rb`: NameError while loading (no `ShareRecheck`)
- `bin/rspec spec/requests/share_recheck_note_spec.rb`: 12 examples, 12 failures (``expected `nil.present?` to be truthy, got false``)
- `bin/rspec spec/requests/shared_catches_spec.rb`: 18 examples, 18 failures (NameError / NoMethodError on `shared_catches_path`, `shared_catch_path`)
- route sweeps and coverage: ``expected `["shared_catches#index"].empty?` to be truthy``, ``expected `["shared_catches#update"].empty?` to be truthy``
- `bin/rspec spec/upgrade_path/verify_data_spec.rb`: `users: unexpected new column(s) share_recheck_done_at`
- `bin/e2e e2e/journeys.spec.ts -g "shared catch check"`: 2 failed, `getByRole('region', { name: 'Please check which catches you share' })` element(s) not found
- Round 2, `bin/rspec spec/requests/share_recheck_note_spec.rb spec/requests/shared_catches_spec.rb`: 2 failures: `expected: [["Dismiss", "m3-btn m3-btn--tonal"]] got: [["Dismiss", "m3-btn m3-btn--text"]]`; `Expected response to be a redirect to <.../catches> but was a redirect to <.../shared_catches>`
- Round 2, `bin/e2e e2e/gates/accessibility.spec.ts -g "share re-check note"` with the text button: 4 failed, `insufficient color contrast of 3.95` (light) and `3.77` (dark), on both pages
- Not red first: `spec/helpers/share_recheck_helper_spec.rb`, written after the code to close a `bin/risk-score` gap.

**Files:** new `SharedCatchesController`, `ShareRecheck`, `ShareRecheckHelper`, `shared/_share_recheck_note`, `shared_catches/*`, the migration, `e2e/support/backdoor/old_shared_catch.rb` and five specs. Changed: `feed/index`, `catches/index`, `routes.rb`, `schema.rb`, `script/upgrade_path/verify_data.rb` (the new column), `feature_flags.yml`, `app_map.yml`, `e2e/route_coverage.yml`, `e2e/support/gates.ts`, the journeys, the backdoor and the route sweeps.

**For the reviewer:**
- After a dismissal, Back can show Turbo's saved copy of a page with the note still on it; the next load is without it.
- The note does not stop at catches edited before the fix, as decided. It also shows to anglers who never tried to unshare.
- Interpreted: "newest first" and the row's date use the catch date (`caught_at`), like the logbook. Any `?page=`, page 1 included, counts as a paged request.
- "Make private" and the sizes use no-break spaces so they stay on one line on a phone (no utility class for it, no new CSS allowed).
- The journey waits for Turbo to finish replacing its cached logbook before tapping "Dismiss"; without that it failed once, clicking the copy.

## Review
Verdict: approve

Round 2, 2026-12-22. Range `dcdea4a2..7cfb89f3` (PR 431), against the amended card (criteria 1 and 5, the judge's rulings after QA round 1).
History: round 1 approve at `dcdea4a2`, 0 findings, 2 optional (the flag-off redirect, now done; a dismissal that fails to save, left as the judge ruled). It covered the rest of the branch, `d7f2b7eb..dcdea4a2`: owner scoping, who gets the note, the write on a GET, the migration, "Make private" matching the edit form, 20 of 20 mutations caught. This round changes none of that.

Findings: none.

CI: `CI gate` is success on `7cfb89f3cc8e5f5371d96222be990c8885f512e5` (22:23:48Z), no failed or cancelled check. The branch is still based on `d7f2b7eb`; `main` is at `6410a451`. A trial merge has no conflicts, but the catch-up still has to run.

What was checked:
- **"Dismiss" is `m3-btn--tonal`** and `share_recheck_note_spec.rb` pins it. No new CSS, wording unchanged.
- **The axe test, run by the reviewer with `bin/e2e`** (feed and logbook, both themes, both viewports):
  - as pushed: 4 passed;
  - with the text button back: 4 failed, on both pages, contrast 3.95 in light and 3.77 in dark, only on "Dismiss";
  - with the note never rendered: 4 failed with "the note is on /feed", before axe runs. The same check is made on `/catches`, so the test cannot pass without the note on either page.
  - It has its own angler. The shared gates world is untouched, `EXCLUSIONS` is still empty, and CI's Playwright job runs the file.
- **Flag off, "Make private" without JavaScript** hides the catch and goes to `catches_path`, which loads with no alert. Always redirecting to the list, or always to the logbook, each fails a spec. The Turbo answer and the owner-scoped lookup are unchanged, and `index` keeps the same flag check through `list_available?`.
- **Order:** failing tests (`eeb93aed`) come before the code (`7cfb89f3`). The one edited assertion follows the judge's ruling; nothing is loosened. `docs/app_map.yml` describes both changes.

Also run in a scratch copy with its own databases (since removed): the card's specs with the ownership sweep, 79 examples, 0 failures; RuboCop on the controller and its spec, clean. The journey was not run by the reviewer; it is green in CI.

Optional: none.

Review-only principles: 1 ok (no spot or place on the note or list), 2 n/a, 3 n/a (no disabled checks), 4 n/a, 5 n/a (no form inside a turbo-frame), 6 ok (feed seed, anchor and items untouched), 7 n/a, 8 ok (no backfill, no callbacks), 9 ok (each new test fails without its change), 10 ok (own catches only; visibility only narrows), 11 ok (journey and axe test run on desktop and mobile), 12 ok (diff and commits; the PR body has the standard requester line)

### Batch A (2026-12-23)
Verdict: approve, 0 findings. PR 437, head `aee1f63f0997bd8b3d34c0ad05751850f585324c`, base `27ad1470`. `CI gate` is green on that exact head.
- This card's added and removed lines are the same in the batch as on `7cfb89f3`, and every merge is exactly what git produces by itself.
- Own run in a scratch copy: the batch's changed specs (system specs left to CI) plus the caching, analytics, blog, feed and logbook specs, 980 examples, 0 failures.
- With a privacy signal on, probed against S2F-170's code: the list, "Make private", "Dismiss" and the note all work, and the list and "Make private" answers carry `Vary: DNT, Sec-GPC`.
- The migration is the only one in the batch and the newest version in `schema.rb`; upgrade path and rollback safety passed in CI.

### Batch A catch-up (2026-12-23)
Verdict: approve, 0 findings. PR 437, head `a46a1e437d29a0fedd8daa28717efb287cad6673`, caught up with main `a290526f` (PR 438). `CI gate` is green on that exact head.
- Diff identity: same added and removed lines in every file; old `27ad1470..aee1f63f`, new `a290526f..a46a1e43`. `bin/catch-up-check` says not clean only because main also edited `config/initializers/sentry.rb`, `spec/initializers/sentry_spec.rb` and `e2e/journeys.spec.ts`, so those were read for meaning. Both merges are exactly what git produces by itself.
- Own run in a scratch copy, in four parallel parts with a database each: 1,938 examples, 0 failures (system specs and the browser journeys left to CI).
- "Make private" with PR 438's new personal best rule, probed with mixed lengths and weights: hiding a catch can move the badge other anglers see to another public catch, or remove it when fewer than two measured public catches are left. The owner's own badge does not move, so no notice is missed, and the hidden catch stays closed to others.

### PR 431 catch-up (2026-12-23)
Verdict: approve, 0 findings. PR 431, head `fd56cd2888b960510dc6a23c8d6918d6560a0ff6`, caught up with main `98afacbf`. `CI gate` is success on that exact head (06:09:27Z), no failed or cancelled check.
- Diff identity: not the same by the strict rule, so this was a review of the overlap and not a carried-over verdict. Old `d7f2b7eb..7cfb89f3`, new `98afacbf..fd56cd28`. `bin/catch-up-check` says not clean, only for `e2e/journeys.spec.ts`: main also edited it, and this card's block starts at line 990 instead of 940. Every added and removed line is the same in every file, and the merge is exactly what git produces by itself.
- `e2e/journeys.spec.ts`: main's changes (trip dates, forecast card, mixed personal bests) are in other tests and new helpers; the shared-catch journey uses none of them.
- PR 400 (photo GPS re-scrub), not in batch A: no shared file. Its new `after_save` acts only on a photo assigned in the same save, and "Make private" assigns none. Probed: hiding a catch with a photo queues no job and leaves the photo's record unchanged; a re-scrub that runs later leaves the catch hidden and the photo attached.
- S2F-170 (privacy signal): no shared file. Probed with DNT and Global Privacy Control on: the note, the list, "Make private" and "Dismiss" work, and the list and "Make private" answers carry both headers in `Vary`.
- Own run in a scratch copy: the card's specs, route sweeps, catches, feed, photo upload and scrub, personal bests and privacy signal specs, 1,620 examples, 0 failures; `bin/app-map --check` and `bin/migration-guard` pass. System specs and Playwright were left to CI.
- Not a clean catch-up under step 7 of `docs/agent_workflow.md`, so QA and the checks are due on this head too.

## Migrations
Verdict: pass

2026-12-23, PR 431 (ships alone), head `fd56cd2888b960510dc6a23c8d6918d6560a0ff6`, base `98afacbf` (main, and production v280). `db/migrate/20261222200000_add_share_recheck_done_at_to_users.rb` (blob `24ddb42e`, unchanged) is the only migration.
History: pass, 0 findings, 2026-12-22 at `dcdea4a2` (PR 431) and 2026-12-23 at `a46a1e43` (PR 437, batch A).

**Script:** `bin/migration-guard --base 98afacbf`: `Migration guard: pass (1 migration(s))`, exit 0.

**Findings:** none. One nullable datetime on `users`, no default, index or backfill, added under `with_lock_retries`. `db/schema.rb` differs from v280's by the version and that column.

**Round trip** (scratch `spot2fish_guard_s2f172`, dropped):

| Step | Result |
| --- | --- |
| load v280's schema | ok |
| `db:migrate` | ok |
| committed `db/schema.rb` matches | ok |
| `db:rollback STEP=1` | ok |
| rolled-back schema equals v280's (version line aside) | ok, empty diff |
| `db:migrate` again, schema matches | ok |
| `up` again with the column already there (version row deleted) | ok, schema matches |

**v280's code on the migrated schema:** a worktree of `98afacbf` with this head's `db/schema.rb` loaded: `bin/rspec spec/models spec/requests spec/services spec/controllers spec/jobs`, 3755 examples, 0 failures, 13 pending. The column was still there afterwards. Scratch database dropped.
Not run here: system and browser tests, and the production-mode HTTP and mixed-release run against v280.

**CI on `fd56cd28`:** "Old release on the new schema", "Deployed schema migrates to this commit" and `CI gate` are success. The first two start from the pin, 954fc19c, not from v280.

**Notes, not findings against this PR:**
- `db/rollback_safety.yml` and `DEPLOYED_SHA` in `bin/ci-upgrade-path` still pin 954fc19c; production is v280.
- `card/S2F-160-161-162-167-batch` and `card/S2F-168-171-172-164-batch` carry a migration at this same path (identical blob at the last check), so it is not a second migration.
- The later card that drops the column needs `ignored_columns` shipped in an earlier release first.

## QA
Verdict: pass

Round 3, 2026-12-23, PR 431 alone, head `fd56cd2888b960510dc6a23c8d6918d6560a0ff6`, caught up with main `98afacbf`. By hand: desktop and phone sizes, `share_recheck_note` on and off (two servers, same data and session).
History: round 1 card-wrong at dcdea4a2 ("Dismiss" too faint); round 2 pass at 7cfb89f3; batch A (PR 437) pass at aee1f63f and a46a1e43.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1 Note on feed and logbook, readable | pass | Journey and the note's accessibility test pass (both themes, both sizes). By hand: on `/feed`, `/catches` and the iOS variant; not on the catches filter, logbook page 2, Discover or a profile; no sideways scroll |
| 2 Who never sees it | pass | By hand, no note for: nothing shared, only a private old catch, account made after the fix, catch logged at the cut-off. The older accounts among them were marked done; the new one had nothing written. Query counts: request spec |
| 3 List and "Make private" | pass | Own public catches only, newest first. A catch with an uploaded GPS photo that held the Trophy Case record: "Private now" has focus; gone from the follower's feed, the profile, the Trophy Case and its address; the record went to the next catch. The follower's personal-best chip moved to the next public catch, then went when one was left; the owner's stayed |
| 4 Dismiss | pass | No reload, focus on the list, gone from both pages here and in a second browser |
| 5 Refusals and flag off | pass | Another angler's id answers like a missing one and that catch stays public; signed out goes to sign-in. Flag off: no note, no list; "Make private" still works and ends on the logbook; "Dismiss" is remembered |
| 6 Migration | pass | Its spec, all examples |

**Photo re-scrub (PR 400):** "Make private" left the stored photo unchanged (same file, checksum and attachment) and queued no photo job; the owner still sees the photo.

**Ran:** the card's five spec files plus catches, feed welcome-back, personal bests, photo upload and scrub, trophy and routing specs: 1,540 examples, 0 failures. The five files (46 examples) also at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day. `bin/e2e`: 18 passed (this journey, "unticking share", the personal-best journeys, the accessibility test), on Chromium 1259, the build this Playwright uses. Own browser walk: 6 of 6.

**Not run or tested:** `bin/verify --fast` and `bin/spec-for` (the conflict-resolver ran the first on this head); a real iPhone, a screen reader, the `admins` and `pct:25` stages. With the flag off, "Make private" and "Dismiss" were sent as plain requests this time; tapping them on an open page was tested in round 2.

No tests added, nothing pushed. Screenshots: `/tmp/qa172/shots/`.

## Risk
Round 2, 2026-12-23, this card alone (PR 431), head `fd56cd2888b960510dc6a23c8d6918d6560a0ff6`, base `origin/main` `98afacbfd952eeb8bff8b1469f3c278a5ece1e79`.
History: round 1 (batch A, PR 437, `a46a1e43`): auto_merge/high, 49/49 for the four cards, no stops.

Verdict: auto_merge

- Tier high, 55 structural points: schema 15 (the migration, `db/schema.rb`), feed 10 (`feed/index`), routes 5, size 25. 31 files, 1,174 lines.
- Changed-line coverage 100% (34/34), tier needs 95%. Branch arms 12/12.
- Gaps: none. Hard stops: none. No raise: the added and removed lines are the same as at `7cfb89f3`, reviewed before.
- The one migration adds `users.share_recheck_done_at` (nullable, no default, no backfill); `bin/migration-guard` pass. The `share_recheck_note` flag entry is class `ui` and starts off.
- CI on the head: `CI gate` success (completed 06:09:27Z, read 06:22Z), no failed check.
- Local run: a subset (card specs, `catches`, `feed`, `spec/routing`): 1,388 examples, 0 failures. The whole suite is left to CI.

## Conflicts
Verdict: resolved (2026-12-23, main `98afacbf` merged into the branch as `fd56cd28`)

History: first catch-up of this branch itself; batch A (PR 437, not used for now) merged the same head earlier without conflicts.

Git merged every file without a conflict and nothing was edited by hand. This card's added and removed lines are the same before and after in all 31 files. Files both sides changed:
- `e2e/journeys.spec.ts`: main added trip, forecast, personal-best and other journeys, this card its "shared catch check". Both kept.
- `docs/app_map.yml`: both sides' entries kept.

Meaning:
- Migration: `20261222200000` is still newer than anything on main (`20261221120000`), and `db/schema.rb` differs from main only by this card's version and column. `bin/migration-guard` passes.
- PR 400 (S2F-145) wanted a photo whose upload-time GPS scrub failed to be scrubbed again after the save. Its `after_save` hook does nothing unless a photo was just assigned, so "Make private" does not trigger it.
- S2F-154 changed how the personal best ranks; "Make private" still only sets `public`, and the chip is worked out when a page is shown.

Checks on `fd56cd28`: before the push, this card's specs plus catches, feed, uploaded image and flag registry: 520 examples, 0 failures; `bin/app-map --check` pass. After it, `bin/verify --fast` pass (3,191 examples, 0 failures, 63 pending; 150 JS tests); `bin/lint` and `yarn budget` pass; `bin/e2e` "shared catch check", "unticking share", the personal-best journeys and the note's accessibility test in both themes: 18 passed, desktop and phone, on the local Chromium 1243 (CI uses 1259). `CI gate` on this head not read.

Catch-up: not clean
Old base `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`, old head `7cfb89f3cc8e5f5371d96222be990c8885f512e5`, new main `98afacbfd952eeb8bff8b1469f3c278a5ece1e79`, new head `fd56cd2888b960510dc6a23c8d6918d6560a0ff6`. Reasons from `bin/catch-up-check`:
- main changed `e2e/journeys.spec.ts`, which the card's diff touches
- the card's diff of `e2e/journeys.spec.ts` differs after the catch-up
- (registry `docs/app_map.yml` changed on both sides: allowed)

## Release
- Merged: PR 431, `0ff5c11afec389cd91448462351b8692e28a04f9`, 2026-12-23T06:29:55Z.
- Heroku: v281, created **2026-12-23T06:33:47Z**. Previous and rollback target: v280, commit `98afacbfd952eeb8bff8b1469f3c278a5ece1e79`.
- Migration: `20261222200000_add_share_recheck_done_at_to_users` (nullable `users.share_recheck_done_at`). `/up/ready` reports migrations ok. A code rollback does not need `db:rollback`.
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51267077041 (curl checks 26 of 26; Playwright 72 passed).
- Sentry watch: healthy, no regression reasons, to 07:05:57Z. Foreground windows with the same `--since`: 8 min (5 checks, ended 06:43:26Z), 8 min (5, 06:51:39Z), 8 min (5, 06:59:47Z), 5 min (4, 07:05:57Z). `monitor.yml` did not run inside the watch.
- Live, read-only, `https://www.spot2fish.com` (06:35Z and 07:05Z): `/up/ready` ok, `/up/revision` is this commit, `/shared_catches` answers 302 to `/users/sign_in` when signed out. The signed-in note was not checked live (flag off).
- Later release during the watch: v282 at 07:04:02Z, "Set FEATURE_PERSONAL_BESTS config vars", same commit. It came after the 30 minutes (ended 07:03:47Z) and needs its own watch.
- Flag: `share_recheck_note` off; not changed by this stage.
- Undone: nothing.
- Status: released.
