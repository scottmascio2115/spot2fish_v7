---
id: S2F-012
title: The "Your spots are waiting" recap email and who it is for exist (nothing sends it yet)
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/medium              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 277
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/277 (branch `claude/s2f-012-winback-email`, head 4a6f74a). It is stacked on #263 (S2F-014, head ef468c0). Once #263 merges, merge `main` into this branch (no rebase). The orchestrator gave this branch name. The front matter's `card/S2F-012-winback-email` was not used.
- bin/verify: green, 2026-12-13. Cloud session, so the stages were run by hand: `bin/app-map --check`, the non-system `bin/rspec` (4225 examples, 0 failures; system specs excluded because Chrome cannot start here), `bin/rubocop`, `bin/lint` (erb_lint, ESLint, tsc, migration guard), `bundle exec brakeman` and `yarn test` (292 passed) all passed. `CI gate` is the proof for system specs and Playwright.
- Gates on the diff: `bin/changed-lines-coverage --only ruby` against #263's head is 100% for lines and branch arms. Against `origin/main` it also lists #263's own mailer lines, because only the winback specs were run locally; #263's own specs cover those lines. `bin/tests-accompany-code` is satisfied by three new spec files. No `config/mutation.yml` subject was touched.
- Clock: all specs freeze the clock at 2026-12-13 12:00. The 46 examples pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.
- Hand mutations: each of the following made at least one new spec fail: removing the owner check, the soft-delete check or NULLS LAST; widening the started-trip bound; dropping the confirmed, opt-out or spot-activity rules; and changing the 30-day or 90-day window.
- Files: app/services/winback_audience.rb, app/services/winback_recap.rb, app/mailers/winback_mailer.rb, app/views/winback_mailer/recap.html.erb, docs/app_map.yml (email_broadcasts code/specs/summary/notes), spec/services/winback_audience_spec.rb, spec/services/winback_recap_spec.rb, spec/mailers/winback_mailer_spec.rb.
- Criteria: 1 → winback_audience_spec (one example per rule, 89 vs 91 days, `now:` honoured, SQL EXISTS). 2 → winback_mailer_spec "renders the recap from the member's own logbook" and "omits empty sections". 3 → winback_recap_spec "best catch puts missing length and weight last" (plus all-NULL and tie-break). 4 → winback_mailer_spec "names only the member's own spot and never coordinates". 5 → winback_mailer_spec "unsubscribes from the winback type" (signed_unsubscribe on and off; a real one-click POST opts out of winback only).
- For the reviewer:
  - Flag: following the Design decisions, the mailer does not check `winback_email`, and nothing in this PR calls it, so nothing user-visible changes and there is no flag-off example to add. S2F-015's job and S2F-013's preview must check the flag. No FEATURE_ variable was set anywhere.
  - Privacy: the email has no location_label, city, address, map or coordinates. The only image is the inline CID logo. A shared trip shows only its name and start date.
  - "Filled" button: the email link carries `m3-btn m3-btn--filled` for the house linter and spec, plus inline styles, because mail clients load no stylesheet.
  - Measurements are written as the catch card writes them (a float prints as "24.0 in"), with any missing part left out instead of the card's "—".
  - The audience keeps the founder, because it reuses `User.marketing_recipients` (judge accepted this). It does not reuse `AnglerActivity.anglers`, which drops all official accounts.
  - No schema change: `users.winback_email_sent_at` already exists from S2F-010's migration.

- Privacy MED fix (2026-12-13, head df21f96, PR 277 body updated). Privacy MED (`user.trips` printed the free-text name of a trip another member created and invited this member to): `WinbackRecap#last_trip` now filters on `creator_id: user.id`, so invited trips and legacy trips with a NULL creator are left out, and the "Last trip" section is omitted when no trip of the member's own qualifies. Tests written first and seen failing (3 red), then green: winback_recap_spec "skips a later trip another member created and invited the member to" and "is nil when the only started trips were created by someone else or have no recorded creator"; winback_mailer_spec "omits the trip section when the only started trip was created by another member". Existing trip fixtures in both specs now set `creator: user`, because they describe the member's own trips. Service comment and the app_map notes (email_broadcasts) were updated to match.
  - Checks run (cloud session): winback specs (50 examples) pass with the default clock and under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. Non-system `bin/rspec` passed (4229 examples, 0 failures, 62 pending). Full `bin/rubocop` is clean and `bin/app-map --check` passes. The changed line in app/ is run by the new specs. bin/lint, brakeman and yarn test were not re-run, because this change touches no ERB, JS or migration.
  - Stacked PR 278 (S2F-013, based at 4a6f74a) was not touched. It will need `origin/claude/s2f-012-winback-email` merged in to pick up this fix.

## Review
History: round 1 (this one).

Verdict: approve

Range reviewed: `git diff ef468c0 4a6f74a` (stacked on #263 / S2F-014 head ef468c0; only this card's two commits). `CI gate` on 4a6f74a: completed / success (REST check-runs, polled until finished).

Findings: none blocking.

Checked:
- Criteria 1-5 each have specs that would fail without the code (audience: one example per rule, 89/91 days, `now:` honoured, EXISTS SQL; recap: NULLS LAST ordering, all-NULL, tie-break, soft-delete, owner check, started-trip bound; mailer: own-logbook render, empty sections omitted, no coordinates/address/city/map/other member, cid-only images, typed `winback` headers plus a real one-click POST with `signed_unsubscribe` both on and off, which opts out of winback only).
- Scott's condition: nothing in the app, lib, config or scripts calls `WinbackMailer` or `WinbackAudience`. The mailer does not check `winback_email` or set `winback_email_sent_at`, and Design decisions says so (the S2F-015 job and the S2F-013 preview must check it). No FEATURE_ variable is set. Per-type opt-out and the 90-day re-send window are in the audience. The once-a-day cap per angler belongs to S2F-015's job (out of scope here).
- SQL safety: the opt-out filter binds its value (`'? = ANY(users.email_opt_outs)'`), the column is `null: false default []`, and the subqueries are built with Arel. N+1: the recap runs at most 6 queries per member (spec), using `includes(:fish, :spot)` with memoized readers.
- XSS: ERB escapes everything (trip name, spot name, display name). No email address appears in the body.
- App map: the four files and three specs are listed under `email_broadcasts`, and the summary and notes are updated truthfully. No schema change. No `.github/`, `script/ci/` or `bin/ci-*` changes.

Optional:
- A shared trip's name may have been written by another trip member. The card accepts name and start date, so this is fine; S2F-013's preview is a good place to look at it.

Review-only principles: 1 ok (no coordinates, map, address or city in the email; spot name only to its owner) · 2 n/a (email to the owner, not a signed-out surface) · 3 n/a (no disables added) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (only `FeatureFlag` is stubbed, and it is not the thing under test) · 10 ok (own logbook only, nothing shown about other members) · 11 n/a (email, no app UI) · 12 ok (commit messages and comments have no personal data; spec names are made up)

### Round 2 (2026-12-13, privacy MED fix)
History: round 1 approved at 4a6f74a; round 2 (this one).

Verdict: approve

Range reviewed: `git diff 41d9d2d df21f96` (QA's test-only commit 41d9d2d, then the privacy fix df21f96). `CI gate` on df21f96: completed / success (REST check-runs, polled until finished).

Findings: none blocking.

Checked:
- The privacy MED is closed. app/services/winback_recap.rb:60 now reads `user.trips.where(creator_id: user.id, start_date: ..now)`, so a trip another member created and invited this member to is never printed, and neither is a legacy trip with a NULL creator. `trips.creator_id` exists (FK nullify, indexed). The query count does not change.
- New specs would fail without the fix: recap "skips a later trip another member created and invited the member to" (the other member's trip is the later one), recap "is nil when the only started trips were created by someone else or have no recorded creator", and mailer "omits the trip section when the only started trip was created by another member" (asserts both the section and the trip name are absent).
- No assertion was weakened. The trip factory has no default creator, so the fixtures that describe the member's own trips have to set `creator: user` now. Every expectation is unchanged. The other member's trip in the "latest start" example (no creator, not a member) still checks the membership bound. The "is nil without a started trip" example still checks the start-date bound.
- The app map `email_broadcasts` notes and the service comment describe the new behaviour truthfully. Nothing in scope was touched besides this change.

Review-only principles: 1 ok (the change removes a text leak of another member's trip name; still no coordinates) · 2 n/a · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (the new tests fail without the filter; nothing is stubbed) · 10 ok (only the member's own content is shown) · 11 n/a · 12 ok

## QA
History: round 1 (this one), 2026-12-13, head 4a6f74a, then a QA test-only commit 41d9d2d pushed.

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | `WinbackAudience.call(now:)` audience rules | pass | `spec/services/winback_audience_spec.rb` (20 examples, one per rule). Hand mutations were each killed by a named example: dropping marketing_recipients, confirmed, the winback opt-out (or opting out of the wrong type), ever-active, recent catch or recent spot; QUIET 29/31 days; `gt`→`gteq`; `created_at`→`updated_at`; dropping the sent-NULL arm or the re-send window. **Finding, fixed with a test:** `RESEND_AFTER = 89.days` and `lt`→`lteq` survived, because only 89 and 91 days were pinned. QA added "excludes a member sent the email exactly 90 days ago, and includes one sent a second earlier" (commit 41d9d2d), which kills both. |
| 2 | Recap content, subject, button, empty sections omitted | pass | `winback_mailer_spec.rb` "renders the recap from the member's own logbook" and "omits empty sections". Wrong button href and an always-rendered trip section are each caught. A render for the seeded QA Angler (`bin/rails runner`, `.message` only, deliveries=0) gave: subject "🎣 Your spots are waiting", "3 saved spots", best catch "Largemouth Bass 5.5 lb · 21.0 in Dec 10, 2026 at QA Public Pier", the Log a catch button, and no trip section (QA Weekend Trip starts in the future, which is correct). Screenshots: `/tmp/s2f012qa/recap_mobile.png` (375px, no horizontal scroll, readable) and `/tmp/s2f012qa/recap_desktop.png`. |
| 3 | Best catch ordering, NULLS LAST | pass | `winback_recap_spec.rb` "best catch puts missing length and weight last". Removing NULLS LAST on length or on weight, swapping the length/weight order, `caught_at` ASC and id ASC each fail a named example. |
| 4 | Own spot only, no coordinates/map/address/other member | pass | `winback_mailer_spec.rb` "names only the member's own spot and never coordinates". Dropping the owner check or the soft-delete check fails mailer and recap examples. In the seeded render, no QA spot lat/long (raw or rounded), address or city appears; there are no map references, no QA Friend and no email address; the only image is a `cid:` logo. |
| 5 | Typed `winback` unsubscribe link + headers; one-click POST opts out of winback only | pass | `winback_mailer_spec.rb` "unsubscribes from the winback type" (`signed_unsubscribe` stubbed true and false). Dropping `unsubscribable`, or using a different type, fails. The seeded render has `List-Unsubscribe: <…/unsubscribe?token=…&type=winback>` and `List-Unsubscribe-Post: List-Unsubscribe=One-Click`, and the footer Unsubscribe link is present. |

- Flag `winback_email`: nothing in app/lib/config/script calls `WinbackMailer` or `WinbackAudience` (grep), so with the flag off the behaviour is unchanged (nothing sends). The flag check belongs to S2F-015 and S2F-013. No FEATURE_ variable was set. No mail was delivered.
- Unhappy paths: a member with no catches or trips gets a spots-only email ("0 saved spots" + button). `fish_id`, `caught_at` and trip `name`/`start_date` are NOT NULL, so the view has no nil crash path. A best catch at another member's spot, or at a soft-deleted spot, shows no spot name. No web route was added, so signed-out, blocked-user and `:app` checks do not apply.
- Clock: 47 examples pass with SPEC_CLOCK utc-midnight, month-end, year-end and leap-day; every spec freezes time at 2026-12-13 12:00.
- Gates on 4a6f74a (REST check-runs): CI gate, Tests accompany code, RSpec (changed-lines step), RSpec system/non-system and Mutants (4/4) are all success. No `config/mutation.yml` subject was touched.
- Verify (cloud session, stages run by hand on 41d9d2d): `bin/app-map --check` ok; `bin/rspec` without system specs (`--exclude-pattern "spec/system/**/*_spec.rb"`): 4226 examples, 0 failures, 62 pending; `bin/rubocop` clean; `bin/lint` ok; `bundle exec brakeman` 0 warnings; `yarn test` 292 passed. System specs were not run here; CI is the proof for them.
- Pushed a test-only commit 41d9d2d. The orchestrator should re-score risk on the new head.

Verdict: pass

## Risk
History: round 1 auto_merge/medium at 41d9d2d; round 2 (this one) at df21f96 after the privacy fix.

Verdict: auto_merge

- Tier: medium, 25 structural points (+5 jobs_mail: `app/mailers/winback_mailer.rb`, `app/views/winback_mailer/recap.html.erb`; +20 size), 8 files, 719 lines.
- Scored with `--base ef468c0` (stacked on PR 263 / S2F-014). Re-score against `origin/main` after #263 merges.
- Changed-line coverage 100.0% (49/49); the tier needs 90%.
- Coverage run: `yarn test:coverage` (100% lines), then `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 4229 examples, 0 failures, 62 pending. System specs are proven by `CI gate`.
- `CI gate` on df21f96: success.
- Hard stops: none. No schema, flag change, secrets, billing or `ios/` change.
- Sanity check: no gaps. The recap's last trip now comes only from trips the member created (spec'd). Nothing calls `WinbackMailer` or `WinbackAudience`, so nothing sends.
- Gaps: 0.

## Privacy
- 2026-12-13 privacy-auditor at 41d9d2d (diff ef468c0..41d9d2d): no coordinate/other-member leak. MED: app/services/winback_recap.rb:57 `user.trips` includes trips another member created and invited this member to; the email prints that free-text trip name. Fix before release: limit to trips the member created (`creator_id: user.id`), or drop the section. LOW: spot and trip names are user-entered text (autoescaped; own spot only) — no action.
- 2026-12-13 orchestrator: privacy MED closed at df21f96 (re-review approve, CI green); QA verdicts carry (fix is a narrowing filter with its own specs).

## Conflicts

- 2026-12-13 release batch C catch-up: merged origin/main (7814042, trophy chain S2F-031..036 + welcome-back) into claude/s2f-012-winback-email.
  - Conflicted: `docs/app_map.yml` (email feature). This side added the win-back summary clause, three winback spec globs and the Win-back notes paragraph; main added the "Manage email settings"/Types (winback + trophy_beaten) notes paragraph. Kept both: summary and spec list from this branch, main's Types paragraph followed by this branch's Win-back paragraph.
  - `EmailPreferences::TYPES` auto-merged to `%w[winback trophy_beaten]`. No gate files (config/mutation.yml, .github/, script/ci/, bin/ci-*) differ from main.
  - Local: bin/app-map --check OK; rubocop on the 6 changed Ruby files clean; bin/spec-for --no-system over the branch diff 169 examples, 0 failures (app_map.yml maps no specs). bin/verify not run (cloud session); CI gate on 402458a: success.
  - Verdict: resolved
  - Catch-up: not clean (conflict in docs/app_map.yml, which main also changed). Old base b0ac961, old head df21f96, new main 7814042, new head 402458a.

## Release

2026-12-13: batch C, PR 277 merged (merge commit) as 5637bb986f1f08272634ae1fd22303e79bf968aa; rollback target Heroku v149 (7814042). Win-back email stays off: no FEATURE_WINBACK_EMAIL set.

Release verified (release-watcher, batch C: S2F-012, 013, 015): Heroku v150 (3d58a08) released 2026-12-13T23:03:57Z, previous v149 (7814042); gate run 49176388122 (Post-deploy gate 3d58a08) success; Sentry watch healthy (three 10-minute chunks ending 23:14:43Z, 23:35:41Z, 23:46:56Z; the chunk started at 23:15 hit my own 590s shell timeout and was re-run); monitor.yml no red run after release. FEATURE_WINBACK_EMAIL unset, no flag changes. Status: released.
