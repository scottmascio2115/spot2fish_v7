---
id: S2F-012
title: The "Your spots are waiting" recap email and who it is for exist (nothing sends it yet)
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-007             # the work/ideas.md entry this came from
branch: card/S2F-012-winback-email
depends_on: [S2F-010, S2F-014]   # both halves of the unsubscribe work: opt-out storage/page and the signed link + headers helper
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: winback_email     # the email only goes out through S2F-015's job (per-recipient check) and S2F-013's admin preview
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-014, S2F-015]     # S2F-014: shared footer + unsubscribable helper; S2F-015: email_broadcasts app-map entry
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [spot-privacy, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
I-007: an angler who stops logging hears nothing from Spot2Fish unless someone follows or comments on them, so
quiet anglers drift away. A one-time recap of their own logbook (spots, best catch, last trip) with a button to
log a catch gives them a reason to come back. Moves the quarter's number, weekly active anglers (logged a catch
or saved a spot). This card builds the audience query, the recap data and the email; S2F-015 sends it daily and
S2F-013 lets an admin preview it. Scott's condition: real sends are switched on only by Scott (S2F-015 DEFERRED).

## Acceptance criteria

1. `WinbackAudience.call(now:)` returns exactly the members who: are in `User.marketing_recipients` (real, enrolled,
   non-persona, has an address), have `confirmed_at` set, are not opted out of `winback`, have at least one catch
   or saved spot ever, have no catch created and no spot saved (`user_spots.created_at`) in the 30 days before
   `now`, and have `winback_email_sent_at` NULL or more than 90 days before `now`.
   Verify: `spec/services/winback_audience_spec.rb` (one example per rule: includes a lapsed angler; excludes recent catch, recent spot, never active, opted out of winback, email_enrolled false, official persona, smoke account, unconfirmed, sent 89 days ago; includes sent 91 days ago)
2. `WinbackMailer.recap(user_id)` sends to that member with subject "🎣 Your spots are waiting" and shows: their
   count of saved spots (not soft-deleted), their best catch (species, length/weight as the catch card formats
   them, date), their most recent trip that has started (name and start date), and a filled "Log a catch" button
   to `<mailer_site_url>/catches/new`. Sections with no data (no catches, no trips) are left out, not shown empty.
   Verify: `spec/mailers/winback_mailer_spec.rb` "renders the recap from the member's own logbook" and "omits empty sections"
3. The best catch is the one with the greatest length, then greatest weight, then latest `caught_at`, with NULL
   length or weight sorted last: a catch with no length never beats one with a length, and one with no weight never
   beats one of equal length with a weight.
   Verify: `spec/services/winback_recap_spec.rb` "best catch puts missing length and weight last" (a 24-inch catch beats a later catch with NULL length; equal lengths: weighed beats NULL weight; all NULL: latest caught_at)
4. The best catch's spot is named only when the member owns that spot (`Spot#owned_by?`) and it is not
   soft-deleted; the email contains no latitude, longitude, map image, map link, address or another member's data.
   Verify: `spec/mailers/winback_mailer_spec.rb` "names only the member's own spot and never coordinates"
5. The email carries the signed unsubscribe link and `List-Unsubscribe` headers for type `winback` (S2F-014's typed
   `unsubscribable`, set whatever `signed_unsubscribe` says), and a one-click POST to that link opts the member out
   of win-back emails only.
   Verify: `spec/mailers/winback_mailer_spec.rb` "unsubscribes from the winback type" (with `signed_unsubscribe` stubbed off and on)

## Design decisions

- Code: `app/services/winback_audience.rb` (returns an `ActiveRecord::Relation`, SQL `EXISTS` / `NOT EXISTS`
  subqueries, no Ruby filtering), `app/services/winback_recap.rb` (the per-member data: `spots_count`,
  `best_catch`, `last_trip`, `best_catch_spot_name`), `app/mailers/winback_mailer.rb`,
  `app/views/winback_mailer/recap.html.erb` (renders `layouts/email_footer`).
- "Active" means `catches.created_at` or `user_spots.created_at` (when it was logged), never `caught_at` (which
  can be backdated) and never page views or sign-ins.
- Best catch (judge fix 4): `catches.length` and `weight` are nullable floats, so order with
  `Arel.sql('length DESC NULLS LAST, weight DESC NULLS LAST, caught_at DESC NULLS LAST, id DESC')` (Postgres
  `NULLS LAST`; plain `DESC` would put NULLs first). Catches of any visibility (it is the member's own logbook).
  Species is `catch.fish.name`. Format length/weight as `_catch.html.erb` does ("2.5 lb · 24 in"), leaving out a
  missing part.
- Last trip: the member's trip (via `trip_users`) with the latest `start_date <= now`. Trip name and start date
  only, no other members' names.
- Spot count: the member's `user_spots` whose spot has `deleted_at IS NULL`.
- Greeting uses `user.name` (display name or the existing fallback). No email address rendered in the body.
- `WinbackMailer#recap` calls `unsubscribable(user, type: :winback)` (S2F-014) before `mail`. The mailer does not
  check `winback_email` or touch `winback_email_sent_at`; the job (S2F-015) and the admin preview (S2F-013) decide
  who gets it.
- No AI-written content, no Azure calls.
- App map: add the new files to the `email_broadcasts` feature (code and specs) and update its summary/notes:
  "win-back recap email to lapsed anglers (flag winback_email)".
- Judge: `User.marketing_recipients` keeps the founder account (official + founder) in the audience while S2F-002's metrics leave it out; accepted: he is a real angler with a real logbook, and the email is a reminder of his own data.

## Out of scope
- Sending it: the daily job, the per-run cap, the claim, the run log line, `config/recurring.yml` and the
  flag-default guard (S2F-015).
- Admin preview button and the admin "came back" metric (S2F-013).
- Push notifications, in-app banners, the welcome-back feed card (I-008), crew or year-ago emails (I-010, I-011).

## Notes for the developer
- Invariants: spot privacy (no `lat`/`long`, no `display_lat`, no map in email at all; spot name only to its owner);
  no emails/ids in logs or Sentry (`docs/operations.md` signal rule).
- `User.marketing_recipients` already excludes personas and smoke accounts; reuse it, do not re-derive.
- Keep `WinbackRecap` to a handful of queries per member (`includes(:fish, :spot)` on the best-catch lookup).
- Hot/shared files: `docs/app_map.yml`, `app/views/layouts/_email_footer.html.erb` (read only here).

## Log
- 2026-12-12 refiner: created
- 2026-12-12 judge: revise. Fixes:
  1. 10 criteria (cap 6): split. Keep id S2F-012 for `WinbackAudience`, `WinbackRecap` and `WinbackMailer` (criteria 1-4); move `WinbackEmailJob`, the cap, the claim, the log line, `config/recurring.yml` and the flag-default guard (criteria 5-10) to a new card depending on it.
  2. The job card must depend on S2F-011 too: no send before the settings opt-out exists (strategy, "No surprise emails"). The mailer card depends on both S2F-010 halves (signed link and footer/headers).
  3. Remove "The loop may set `FEATURE_WINBACK_EMAIL=admins`": no agent sets a flag to anything but `off` (release-watcher `flag-off` only; orchestrator never changes Heroku config). DEFERRED must say Scott sets `admins` (his admins-only first run) and later `on`; the loop may only set `off`.
  4. Best catch: `catches.length` and `weight` are nullable floats; the ordering must put NULLs last (a catch with no length must not beat a 24-inch one). State it in Design decisions and cover it in the recap spec.
- 2026-12-12 refiner: revised. Fix 1: split; the job, cap, claim, log, recurring entry and flag guard moved to S2F-015. Fix 2: this card depends on S2F-010 and S2F-014; S2F-015 depends on S2F-011 and S2F-012. Fix 3: the loop-sets-admins line is gone; the DEFERRED note now lives in S2F-015 (Scott sets admins, then on; agents only off). Fix 4: NULLS LAST ordering in Design decisions and criterion 3.
- 2026-12-12 judge: approve (round 2). Split done (5 criteria); depends on both unsubscribe halves; NULLS LAST ordering specified and specced; spot names only to their owner, no coordinates.
