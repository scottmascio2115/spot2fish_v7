---
id: S2F-172
title: Anglers with older shared catches are asked once to check what they share
status: in_review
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
risk: null
pr: 431
---

## Why
Until S2F-166 (Heroku v268, live 2026-12-22 10:52:54Z), unticking "Share this catch with your crew"
on a catch's edit form did nothing: the app said the catch was updated and it stayed public. Some
catches people tried to hide are still public, and nothing records which. Scott said yes on
2026-12-22 (19:22Z) to asking anglers to re-check what they share, in the app, not by email.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Given I have a catch logged before the fix that is still shared, when I open my feed or my logbook, on the web or in the iOS app, a note with the exact text below sits above the posts or the catches. It is there again on every fresh load of the "All" feed and of the logbook until I dismiss it or no longer share a catch from before the fix. It is not on filtered feed views, in pages loaded by scrolling, or on later logbook pages.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch check: the note leads to my shared catches, one tap makes one private, dismissing lasts" (desktop and mobile) · integration: `spec/requests/share_recheck_note_spec.rb` "shows the note with its exact text", "shows it in the logbook", "shows it to the iOS app", "keeps it on the next load", "leaves it out of filtered and paged requests" · unit: `spec/services/share_recheck_spec.rb` "is due while a catch from before the fix is public"
2. Anglers it cannot concern never see it, and it costs them nothing lasting: an account created after the fix causes no extra query; an older account with no shared catch from before the fix causes one lookup and one write on its first load of either page, then none. A shared catch counts whether or not it looks edited.
   Verify: integration: `spec/requests/share_recheck_note_spec.rb` "adds no query for an account created after the fix", "looks once for an older account with nothing shared, then never again", "adds no query after a dismissal" · unit: `spec/services/share_recheck_spec.rb` "counts a catch whose updated_at never moved", "ignores catches logged after the fix"
3. "Check my shared catches" opens a list of all my public catches, newest first, and nobody else's. "Make private" on a row makes that catch private at once: the row says "Private now", a follower no longer sees the catch in the feed or by its address, and it gives up any Trophy Case record. With nothing shared, the page says so.
   Verify: e2e: the journey in criterion 1 (checks as the follower too) · integration: `spec/requests/shared_catches_spec.rb` "lists only my public catches", "makes a catch private", "makes an old catch private even if it no longer passes validation", "hands on its trophy", "says when nothing is shared", "does not query per row"
4. When I tap "Dismiss", the note goes away without a page reload and keyboard focus moves to the list below it. It stays away from both pages, on every device I sign in on, from the next load.
   Verify: e2e: the journey in criterion 1 (dismisses, reloads, then signs in from a second browser context) · integration: `spec/requests/shared_catches_spec.rb` "remembers the dismissal on the account"
5. Refusals: another angler's catch id answers like one that does not exist and that catch stays public; signed-out visitors go to sign-in. With the flag off there is no note, no lookup and no list page, but "Make private" and "Dismiss" on a page already open still work.
   Verify: integration: `spec/requests/shared_catches_spec.rb` "refuses another angler's catch", "sends signed-out visitors to sign in", "hides the list with the flag off", "still makes a catch private with the flag off" and `spec/requests/share_recheck_note_spec.rb` "does nothing with the flag off"
6. The migration only adds one empty column, changes no existing row, can be rolled back and can be run twice.
   Verify: unit: `spec/migrations/add_share_recheck_done_at_to_users_spec.rb` (same examples as `add_trip_forecast_seen_at_to_users_spec.rb`)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

**Exact text**
- Note, icon `info`, title: `Please check which catches you share`
- Note, body: `Until December 22, 2026, unticking "Share this catch with your crew" on a catch you had shared didn't work. We said the catch was updated, but other anglers could still see it. That was our bug. It's fixed, but we can't tell which catches it affected, so please check yours. We're sorry.`
- Note, buttons: `Check my shared catches` (filled link), `Dismiss` (text button)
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
- Turbo replaces only that row, and the "Private now" text takes focus (`tabindex="-1" autofocus`). No snackbar per tap: they pile up over the buttons (I-026). Plain HTML redirects back to the list.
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

## Log
- 2026-12-22 refiner: created
- 2026-12-22 judge: approve (gate 1 round 1): 6 observable criteria with Verify paths, one PR, one additive migration, no hard stop. Changed by the judge: the note also shows in the logbook, through a helper instead of a concern; shorter text; the `/admin` count is a card of its own. No tests run by the judge
- 2026-12-22 developer: PR #431 opened, head dcdea4a2; quick checks green, CI gate still running at hand-off
- 2026-12-22 migration-guard: pass at dcdea4a2 (0 findings): one nullable column; round trip clean; previous release d7f2b7eb works on the new schema
- 2026-12-22 reviewer: approve (round 1) at dcdea4a2, 0 findings, 2 optional; CI gate success on that head; main has moved to 6410a451, catch-up needed

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/431 (head dcdea4a2b6449122378cc4562b64641dc735af0f, base d7f2b7eb = origin/main)

**Checks (2026-12-22):** `bin/verify --fast` pass (3041 examples, 0 failures, 63 pending); `bin/lint` pass; `bin/migration-guard` pass; brakeman 0 warnings; `bin/tests-accompany-code` pass; `bin/changed-lines-coverage --only ruby` 32/32 lines, 10/10 arms; bundle budget pass (application.css 20.8 of 21.0 kB, no CSS added); `bin/risk-score` auto_merge, tier high, no hard stop. The service, request and migration specs also pass at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day.
**CI gate:** still running at hand-off.
**`bin/e2e`:** the journey passes on desktop and mobile, 12 of 12 with `--repeat-each 6`, and again on the final views; accessibility (light, dark) and page hygiene pass with `/shared_catches` added to their page list.
**Not run:** system specs (this machine's chromedriver 147 does not fit its Chrome 158), `bin/ci-upgrade-path`, the full suite. CI runs them.

**Red first** (commit 1, before any code):
- `bin/rspec spec/migrations/add_share_recheck_done_at_to_users_spec.rb`: LoadError on `require ... 20261222200000_add_share_recheck_done_at_to_users.rb`
- `bin/rspec spec/services/share_recheck_spec.rb`: NameError while loading (no `ShareRecheck`)
- `bin/rspec spec/requests/share_recheck_note_spec.rb`: 12 examples, 12 failures (``expected `nil.present?` to be truthy, got false``)
- `bin/rspec spec/requests/shared_catches_spec.rb`: 18 examples, 18 failures (NameError / NoMethodError on `shared_catches_path`, `shared_catch_path`)
- route sweeps and coverage: ``expected `["shared_catches#index"].empty?` to be truthy``, ``expected `["shared_catches#update"].empty?` to be truthy``
- `bin/rspec spec/upgrade_path/verify_data_spec.rb`: `users: unexpected new column(s) share_recheck_done_at`
- `bin/e2e e2e/journeys.spec.ts -g "shared catch check"`: 2 failed, `getByRole('region', { name: 'Please check which catches you share' })` element(s) not found
- Not red first: `spec/helpers/share_recheck_helper_spec.rb`, written after the code to close a `bin/risk-score` gap.

**Files:** new `SharedCatchesController`, `ShareRecheck`, `ShareRecheckHelper`, `shared/_share_recheck_note`, `shared_catches/*`, the migration, `e2e/support/backdoor/old_shared_catch.rb` and five specs. Changed: `feed/index`, `catches/index`, `routes.rb`, `schema.rb`, `script/upgrade_path/verify_data.rb` (the new column), `feature_flags.yml`, `app_map.yml`, `e2e/route_coverage.yml`, `e2e/support/gates.ts`, the journeys, the backdoor and the route sweeps.

**For the reviewer:**
- Plain-HTML "Make private" with the flag off hides the catch, then redirects to the list, which answers "Record not found". Both halves are the card's text, so I kept them.
- After a dismissal, Back can show Turbo's saved copy of a page with the note still on it; the next load is without it.
- The note does not stop at catches edited before the fix, as decided. It also shows to anglers who never tried to unshare.
- Interpreted: "newest first" and the row's date use the catch date (`caught_at`), like the logbook. Any `?page=`, page 1 included, counts as a paged request.
- "Make private" and the sizes use no-break spaces so they stay on one line on a phone (no utility class for it, no new CSS allowed).
- The journey waits for Turbo to finish replacing its cached logbook before tapping "Dismiss"; without that it failed once, clicking the copy.

## Review
Verdict: approve

Round 1, 2026-12-22. Range `d7f2b7eb..dcdea4a2` (PR 431).

Findings: none.

CI: `CI gate` is success on `dcdea4a2b6449122378cc4562b64641dc735af0f` (20:55:20Z), no failed or cancelled check. `main` has since moved to `6410a451` (S2F-170); a trial merge has no conflicts, but the catch-up still has to run.

What was checked:
- **Only the caller's own catches.** The list and "Make private" both start from `current_user.catches`; another angler's id answers like a missing one, and nothing but the id is read from the request.
- **Who gets the note.** Any catch public now and created before 11:00 UTC on 2026-12-22, under review included, edited or not. Nobody the old form could have affected is left out, unless they dismissed the note.
- **Same as the edit form.** A scratch spec did both on identical data: same result for the follower's feed, catches feed, Discover, the angler's profile, the Trophy Case page, the catch's address and the personal-best chip (it moves to the next public catch), and the same number of queued jobs. The record is handed on by the same model callback ("hands on its trophy"). Catches have no broadcasts.
- **Write on a GET.** One `update_column` for an older account with nothing to check, then never again. New and dismissed accounts add no query. With the flag off nothing is looked up or written.
- **Migration.** Down and up again run clean on a scratch database.
- **Text.** The note and list match the card's wording.

Flag off, "Make private" without JavaScript (reproduced): the catch is private, then the page says "Record not found". Not blocking: it takes a flag change while the page is open plus no JavaScript, the catch does end up hidden, and the card fixes both halves. See Optional 1.

Run by the reviewer in a scratch copy with its own database (both removed): the card's specs with the ownership sweep, 78 examples, 0 failures; `spec/routing`, `verify_data_spec.rb` and `catches_spec.rb`, 1275 examples, 0 failures; 20 mutations of the controller, service, helper and views, each caught by at least one spec. Not run: the Playwright journey, only read; it is green in CI.

Failing tests (`8d242db0`) are committed before the code (`552d7686`); later edits to them loosen nothing. The helper spec came after the code, as `## Dev` says; the request specs written first already covered its rules.

Optional:
1. `app/controllers/shared_catches_controller.rb:26`: with the flag off, redirect plain HTML to `catches_path` instead of the hidden list, so hiding a catch never ends in an error message. The card's wording would need the judge's yes.
2. `app/views/shared/_share_recheck_note.html.erb:18`: a dismissal that fails to save still removes the note with no message; it returns on the next load. As the card decides.

Review-only principles: 1 ok (no spot or place on the note or list), 2 n/a, 3 n/a (no disabled checks), 4 n/a, 5 n/a (no form inside a turbo-frame), 6 ok (feed seed, anchor and items untouched), 7 n/a, 8 ok (no backfill, no callbacks), 9 ok (20 of 20 mutations caught), 10 ok (own catches only; visibility only narrows; reported catches are listed to their owner), 11 ok (journey runs on desktop and mobile; no system spec added), 12 ok (diff and commits; the PR body has the standard requester line)

## Migrations
Verdict: pass
Head dcdea4a2b6449122378cc4562b64641dc735af0f. `db/migrate/20261222200000_add_share_recheck_done_at_to_users.rb` (the only one).

**Script:** `bin/migration-guard --base d7f2b7eb` and `--base origin/main` (6410a451): `Migration guard: pass (1 migration(s))`, exit 0 both.

**Findings:** none. Read by hand:
- Expand only: `users.share_recheck_done_at`, datetime, nullable, no default, no index, no backfill, no row written by the migration. Old code ignores it, so a code rollback is safe.
- Lock: `with_lock_retries` + `disable_ddl_transaction!` + `if_not_exists` / `if_exists`, the house pattern.
- Version 20261222200000 is newer than main's 20261221120000; no other remote branch adds a newer or equal one. `db/schema.rb` changes by the version and that column only.

**Round trip** (scratch `spot2fish_guard_s2f172`, dropped afterwards):

| Step | Result |
| --- | --- |
| load main's schema | ok |
| `db:migrate` | ok |
| committed `db/schema.rb` matches | ok |
| `db:rollback STEP=1` | ok |
| rolled-back schema equals main's (version line aside) | ok, empty diff |
| `db:migrate` again, schema matches | ok |
| `up` again with the column already there (version row deleted) | ok, schema matches |

**Against production's release:**
- `db/rollback_safety.yml` pins 954fc19c (schema 20260705222036). CI on dcdea4a2 is green for "Old release on the new schema", "Deployed schema migrates to this commit" and "CI gate". Not repeated here: that release's gems are not installed on this machine.
- The pin is old. `work/decisions.md` (2026-12-22) has production on v274, d7f2b7eb. Its code booted against the migrated scratch database and created, read, updated and destroyed a user (rolled back). This is a model-level check, not the HTTP and mixed-release run CI does.

**Notes, not findings against this PR:**
- The pin in `db/rollback_safety.yml` and `DEPLOYED_SHA` in `bin/ci-upgrade-path` were not moved after later releases.
- main is now 6410a451 (#427, no `db/` change), which `work/decisions.md` records as not released (release freeze). Merging this would put both in the next release; a rollback would then go to d7f2b7eb, checked above.
- The later card that drops the column needs `ignored_columns` shipped in an earlier release first; the deferred note in Out of scope does not say so.
