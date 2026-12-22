---
id: S2F-172
title: Anglers with older shared catches are asked once to check what they share
status: proposed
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
pr: null
---

## Why
Until S2F-166 (Heroku v268, live 2026-12-22 10:52:54Z), unticking "Share this catch with your crew"
on a catch's edit form did nothing: the app said the catch was updated and it stayed public. Some
catches people tried to hide are still public, and nothing records which. Scott said yes on
2026-12-22 (19:22Z) to asking anglers to re-check what they share, in the app, not by email.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Given I have a catch logged before the fix that is still shared, when I open my feed, on the web or in the iOS app, a note with the exact text below sits above the posts. It is there again on every fresh load of the "All" feed until I dismiss it or no longer share a catch from before the fix. It is not on filtered views or in pages loaded by scrolling.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch check: the note leads to my shared catches, one tap makes one private, dismissing lasts" (desktop and mobile) · integration: `spec/requests/share_recheck_note_spec.rb` "shows the note with its exact text", "shows it to the iOS app", "keeps it on the next load", "leaves it out of filtered and paged requests" · unit: `spec/services/share_recheck_spec.rb` "is due while a catch from before the fix is public"
2. Anglers it cannot concern never see it, and it costs them nothing lasting: an account created after the fix causes no extra query; an older account with no shared catch from before the fix causes one lookup and one write on its first feed load, then none. A shared catch counts whether or not it looks edited.
   Verify: integration: `spec/requests/share_recheck_note_spec.rb` "adds no query for an account created after the fix", "looks once for an older account with nothing shared, then never again", "adds no query after a dismissal" · unit: `spec/services/share_recheck_spec.rb` "counts a catch whose updated_at never moved", "ignores catches logged after the fix"
3. "Check my shared catches" opens a list of all my public catches, newest first, and nobody else's. "Make private" on a row makes that catch private at once: the row says "Private now", a follower no longer sees the catch in the feed or by its address, and it gives up any Trophy Case record. With nothing shared, the page says so.
   Verify: e2e: the journey in criterion 1 (checks as the follower too) · integration: `spec/requests/shared_catches_spec.rb` "lists only my public catches", "makes a catch private", "makes an old catch private even if it no longer passes validation", "hands on its trophy", "says when nothing is shared", "does not query per row"
4. When I tap "Dismiss", the note goes away without a page reload and keyboard focus moves to the feed list. It stays away on every device I sign in on.
   Verify: e2e: the journey in criterion 1 (dismisses, reloads, then signs in from a second browser context) · integration: `spec/requests/shared_catches_spec.rb` "remembers the dismissal on the account"
5. Refusals: another angler's catch id answers like one that does not exist and that catch stays public; signed-out visitors go to sign-in. With the flag off there is no note, no lookup and no list page, but "Make private" and "Dismiss" on a page already open still work.
   Verify: integration: `spec/requests/shared_catches_spec.rb` "refuses another angler's catch", "sends signed-out visitors to sign in", "hides the list with the flag off", "still makes a catch private with the flag off" and `spec/requests/share_recheck_note_spec.rb` "does nothing with the flag off"
6. The migration only adds one empty column, changes no existing row, can be rolled back and can be run twice.
   Verify: unit: `spec/migrations/add_share_recheck_done_at_to_users_spec.rb` (same examples as `add_trip_forecast_seen_at_to_users_spec.rb`)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

**Exact text**
- Note, icon `info`, title: `Please check which catches you share`
- Note, body: `We had a bug. Until December 22, 2026, if you edited a shared catch and unticked "Share this catch with your crew", it stayed shared, even though we said it was updated. Other anglers could still see it. The bug is fixed, but we can't tell which catches it affected. Please check that you only share the ones you want to. Sorry about that.`
- Note, buttons: `Check my shared catches` (filled link), `Dismiss` (text button)
- List page, heading: `Your shared catches`
- List page, intro: `Other anglers can see these catches. Choose "Make private" for any you want to keep to yourself. A private catch can't hold a Trophy Case record.`
- List page, row: species (links to the catch), date, and weight/length when logged; button `Make private` with the accessible name `Make private: <species>, <date>`. Afterwards the button's place says `Private now`.
- List page, nothing shared: `You're not sharing any catches right now.`
- List page, link back at the top: `Back to Feed`

**Who sees it**
- Anyone with at least one catch that is public now and was created before `ShareRecheck::FIXED_AT = Time.utc(2026, 12, 22, 11, 0)` (the release went live 10:52:54Z; the few extra minutes cover the restart). Catches under review count.
- Do not narrow it to edited catches. `updated_at` misses the very people we want: unticking the box and changing nothing else saved no change, so `updated_at` never moved (checked 2026-12-22 against `Catch#update!` with the form's values; it moved only when blank text fields turned from NULL into ""). It also moves for unrelated reasons, such as attaching a photo.

**Remembering it**
- One nullable column, `users.share_recheck_done_at` (datetime, no default, no index, no backfill), meaning "nothing more to tell this angler". Copy the pattern of `20261218100000_add_trip_forecast_seen_at_to_users.rb` (`with_lock_retries`, `disable_ddl_transaction!`, `if_not_exists`). Nothing existing fits: `abraham_histories` belongs to the tour, the welcome-back card counts as seen once shown, and a cookie does not follow the account.
- No backfill flagging affected users in the migration: `script/upgrade_path/sql_audit.rb` fails writes to `users`, and loosening it is a gate change.
- `app/services/share_recheck.rb`, `due?`: false without a query when `share_recheck_done_at` is set or the account was created at or after `FIXED_AT`; otherwise one `exists?` on the angler's public catches from before it. If there are none, write the column with `update_column` (no `updated_at` bump) and return false. This is safe for good: an old catch can only become public again by the angler's own choice.

**Where**
- The feed only: it is the page after sign-in, the signed-in home page and the iOS app's Feed tab. Not the logbook, so `CatchesController` and the catches views stay untouched while PRs 408, 413 and 415 are open.
- A concern like `WelcomeBackCard`, same conditions (HTML, no `:page`, type "all"), checking the flag first. It never touches seed, anchor, sources or items. If both cards are due, this one comes first; `welcome_back` is unchanged.

**What the buttons do**
- New `SharedCatchesController`: `GET /shared_catches` (list), `PATCH /shared_catches/:id` (make private), `DELETE /shared_catches/note` (dismiss). Only the list checks the flag; off, it raises `ActiveRecord::RecordNotFound`, handled as everywhere else.
- Make private: find through `current_user.catches`, set `public` to false itself (never from params), `save!(validate: false)` so an old catch that fails a newer validation can still be hidden. Callbacks still run, so the trophy is re-awarded. Repeating it is harmless. No confirm dialog: the edit form can share it again.
- Turbo replaces only that row, and the "Private now" text takes focus (`tabindex="-1" autofocus`). No snackbar per tap: they pile up over the buttons (I-026). Plain HTML redirects back to the list.
- Dismiss: a `button_to` form whose `turbo:submit-end` calls the existing `dismissible#close` with focus target `#feed_items`; the action answers a Turbo request with `head :no_content`, plain HTML with a redirect to the feed. If saving fails, the note comes back on the next load.
- Opening the list does not dismiss the note: someone may leave halfway.
- The list is not paged (rows would shift as catches go private); rows are text only, with `includes(:fish)`.

**Looks**
- No new CSS and no change to the stylesheet budget. The note uses `m3-next-step`, a `<section>` labelled by its title; the list uses `card`, `m3-spot-card__meta`, `m3-btn` and Bootstrap utilities. `info` is already in the icon font.

**Flag and rollout**
- `share_recheck_note`, class `ui`, starts off, `metric: none (temporary bug notice; done when affected anglers have been told)`. The flag gives an instant off switch; S2F-166's `flag: none` exception does not apply, because this is new UI, not the privacy fix.
- Quickest route by the house rules: start `flag-rollout` as soon as the release watch is healthy, then admins 2 h, 25% 24 h, everyone. That is a little over a day after release, plus reviews and watches. No stage is skipped.
- The registry summary starts with `Temporary, remove do not retire:` and names the removal date below, because `bin/flag cleanup` will suggest "retire" (keep the feature) after 3 days.

## Out of scope
- Making any catch private for the angler, email or push, and any change to production data.
- A permanent "shared catches" page or a link to it from the logbook.
- DEFERRED, removal: 60 days after the flag reaches everyone, and not before 2027-02-22, one card deletes the note, concern, service, controller, routes, views, specs and flag entry. A later card drops `users.share_recheck_done_at` (`hard_stop: [user_data_deletion]`). Anglers who first return after that are not told.

## Notes for the developer
- Copy from: `welcome_back_card.rb`, `feed/_welcome_back.html.erb`, `feed_welcome_back_spec.rb`, `trip_forecast_seen_at` (migration and spec).
- The new GET route needs entries in `e2e/route_coverage.yml`, `native_variant_sweep_spec.rb` and any other route sweep that asks. Add new files to `docs/app_map.yml` (catches for the list, feed for the note).
- The journey needs a backdoor command that creates an account and a shared catch with `created_at` before `FIXED_AT`. Set both dates explicitly in specs; never rely on today's date.
- Migration first: it runs in the release phase, before the new code serves. No open PR carried a migration on 2026-12-22; check again. `20261221120000` is main's newest version.
- Invariants: owner-scoped lookups only; no spot names or coordinates on the note or list; feed seed/anchor unchanged; no N+1 (prosopite); `ensure_eula!` stays on. No Skipper use. No Swift: `/shared_catches` opens as a normal screen in the app.

## Log
- 2026-12-22 refiner: created
