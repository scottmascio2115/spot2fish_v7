---
id: S2F-033
title: The previous holder gets a "Your 24-inch walleye record was just beaten" email with a one-click opt-out
status: released
idea: I-009             # the work/ideas.md entry this came from
branch: card/S2F-033-trophy-beaten-email
depends_on: [S2F-032, S2F-014]  # S2F-032: the job and its deliver step; S2F-014: ApplicationMailer#unsubscribable(user, type:)
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: trophy_beaten_notice  # same flag as S2F-032; unset/off in production sends nothing
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-032, S2F-034, S2F-035, S2F-011, S2F-012, S2F-014]  # job file (032/034); email_preferences.rb + unsubscribes (011, 035); mailers + email_broadcasts app map (012, 014)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check, spot-privacy]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 2 }
risk: auto_merge/medium
pr: 280
---

## Why
"Your 24-inch walleye record was just beaten" is the reason I-009 gives an angler to come back. The strategy rule
"No surprise emails or pushes" means a new email type ships with its own one-click opt-out, which S2F-010 (page,
per-type opt-outs) and S2F-014 (`unsubscribable(user, type:)`) already provide. This card adds the email type, the
mailer and the job's email delivery.

The number it moves: weekly active anglers (`work/strategy.md` goal), through behaviour 2, "an angler comes back
between trips". An admin sees it on `/admin` in S2F-036's "Trophy notices" section (members notified in the last
7 days, and how many logged a catch or saved a spot after their notice).

## Acceptance criteria

1. When `TrophyBeatenNoticeJob` delivers to A (whose 24-inch walleye length record a 26-inch walleye beat), A gets
   one email, subject "Your 24-inch walleye record was just beaten", whose body says a 26-inch walleye now holds the
   Longest Walleye trophy and has a filled button "See the Trophy Case" linking to `<mailer_site_url>/trophies`.
   Weight records read "pound" (for example "5.2-pound").
   Verify: `spec/mailers/trophy_beaten_mailer_spec.rb` "names the species, category and both measurements and links to the Trophy Case" and "uses pounds for a weight record"
2. The email names neither the new holder nor any spot, city, state or coordinates of either catch.
   Verify: `spec/mailers/trophy_beaten_mailer_spec.rb` "carries no angler name and no location of either catch"
3. The email carries the typed one-click opt-out: footer link to `/unsubscribe?token=<A's token>&type=trophy_beaten`
   plus `List-Unsubscribe` and `List-Unsubscribe-Post: List-Unsubscribe=One-Click` headers.
   Verify: `spec/mailers/trophy_beaten_mailer_spec.rb` "carries the typed unsubscribe link and headers"
4. Opening that link signed out shows the S2F-010 page naming what will stop, "notices when another angler beats
   your trophy record"; confirming adds `trophy_beaten` to A's `email_opt_outs` and leaves `email_enrolled` and
   any `winback` opt-out as they were.
   Verify: `spec/requests/one_click_unsubscribe_spec.rb` "a trophy_beaten link names the trophy notices and opts out of that type only"
5. When A has opted out of `trophy_beaten` (or has `email_enrolled: false`), the job sends no email; with
   `trophy_beaten` opted out it also does not claim A's daily cap (`trophy_beaten_notified_at` unchanged).
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "sends no email to a member who opted out" and "an opted-out member's cap is not used"
6. An email address is never in the job's args, the JSON log line or a Sentry event the job produces.
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "job args and log line carry ids only"

## Design decisions

- Type: append `trophy_beaten` to `EmailPreferences::TYPES` (no migration) and add
  `'trophy_beaten' => 'notices when another angler beats your trophy record'` to
  `UnsubscribesController::TYPE_DESCRIPTIONS`.
- Mailer: new `TrophyBeatenMailer#record_beaten(recipient, trophy, previous_catch)` in
  `app/mailers/trophy_beaten_mailer.rb`, called with `deliver_later` from the job's `deliver` step
  (job args stay record ids: GlobalID). It calls `unsubscribable(recipient, type: :trophy_beaten)` before `mail`,
  uses the shared mailer layout and footer, and renders both `.html.erb` and `.text.erb` views.
- Order in the job: opt-out check (`recipient.email_type_enabled?(:trophy_beaten)`) only skips the email; the cap
  claim from S2F-032 is skipped only when `trophy_beaten` is in `email_opt_outs` (that opt-out also stops the push,
  S2F-034). A member with `email_enrolled: false` and no type opt-out still uses their cap for a push.
- Copy: subject `"Your #{measure} #{species} record was just beaten"` where measure is
  `"#{value}-inch"` / `"#{value}-pound"` (`number_with_precision(precision: 1, strip_insignificant_zeros: true)`) and
  species is lower-case `fish.name`; body line `"A #{new_measure} #{species} now holds the #{Longest|Heaviest}
  #{Species} trophy. Time to get back on the water."`; button `"See the Trophy Case"` (`m3-btn m3-btn--filled`
  equivalent inline-styled like the other mailers).
- Link: `trophies_url` with host/protocol from `Rails.configuration.x.mailer_site_url` (not `/trophies/:id`: that
  page 404s if the new record later goes under review).
- The email never reads `trophy.spot`, `catch.spot`, `location_label` or the new holder's `user`.
- App map: add the mailer, its views and its spec to the `trophies` feature; add the `trophy_beaten` type to the
  `email_broadcasts` notes.

## Out of scope
- Push (S2F-034) and the `/me/edit` switch (S2F-035).
- A digest of several beaten records: the cap drops extra notices.
- Changing `unsubscribable`, the footer partial or the unsubscribe page beyond the description entry.

## DEFERRED (needs Scott)
- Turning the email on: Scott sets `FEATURE_TROPHY_BEATEN_NOTICE` (`admins`, then `on`). Agents only ever set it
  `off`.
- Scott should set the flag beyond `off` only after S2F-035 (the `/me/edit` switch, which the strategy rule "No
  surprise emails or pushes" requires before a new email or push type goes out) and S2F-036 (the `/admin` metric
  that measures it) are released. Until then it stays unset (off) in production even if this card ships.

## Notes for the developer
- Files: `app/models/concerns/email_preferences.rb`, `app/controllers/unsubscribes_controller.rb`,
  `app/mailers/trophy_beaten_mailer.rb`, `app/views/trophy_beaten_mailer/**`, `app/jobs/trophy_beaten_notice_job.rb`,
  `spec/mailers/trophy_beaten_mailer_spec.rb`, `spec/jobs/trophy_beaten_notice_job_spec.rb`,
  `spec/requests/one_click_unsubscribe_spec.rb`, `docs/app_map.yml`.
- S2F-014 (PR 263) must be on `main` first: it adds `unsubscribable`. Model the mailer spec on
  `spec/mailers/unsubscribe_headers_spec.rb`.
- Adding a type also makes S2F-011's `email_preferences[...]` param accept `trophy_beaten`; that is intended (S2F-035
  adds its switch).
- Invariants: spot privacy (no location of either catch in the email); signal rule (no email or name in logs,
  Sentry, job args).

## Log
- 2026-12-13 refiner: created
- 2026-12-13 judge: revise. Fixes:
  1. The idea has no admin metric (strategy "Measurable": "If no admin metric shows it, the card adds the smallest one that does"). Add a new card S2F-036 (no migration, behind `trophy_beaten_notice`, counts only, constant queries, depends_on S2F-032): on `/admin`, members notified in the last 7 days (`trophy_beaten_notified_at` within 7 days; the cap makes one row per recipient) and how many of them logged a catch or saved a spot after their notice (`AnglerActivity`). Add S2F-036 to this card's `overlaps` if it touches the same files.
  2. Name the number in `## Why`: weekly active anglers, behaviour 2.
  3. In `## DEFERRED (needs Scott)`, say Scott should set the flag beyond `off` only after S2F-035 (the settings switch, which the strategy requires before a new email or push type goes out) and S2F-036 are released. Do not add a criterion for this.
  Criteria 1 to 6, the copy, the `/trophies` link and the opt-out order are fine as written.
- 2026-12-13 refiner: revised per judge fixes 1-3. New card S2F-036 (admin metric on `/admin`, depends on S2F-032); it touches `admin_metrics.rb` and the dashboard view, none of this card's files, so overlaps unchanged. `## Why` names weekly active anglers, behaviour 2; DEFERRED holds the flag until S2F-035 and S2F-036 are released. Criteria unchanged.
- 2026-12-13 judge: approve (round 2). Fixes 1-3 done: S2F-036 carries the admin metric, `## Why` names weekly active anglers, behaviour 2, and DEFERRED holds the flag until S2F-035 and S2F-036 are released. Criteria unchanged, 6, each with a spec; depends_on S2F-014 (not yet on origin/main) must merge first.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

- 2026-12-13 orchestrator: privacy LOW from S2F-032 audit applies here: spec that the payload has no coordinates or spot name, holder named only by public display name or not at all, and trophy_beaten_notified_at never in profile/JSON output.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/280. Branch `claude/s2f-033-trophy-beaten-email`, head bf4e7e7. It is stacked on #274 (S2F-032, on #270) with `origin/main` (incl. S2F-014 aff2044) merged in cleanly, and will be caught up by merge after those land.
- bin/verify: not run as a whole (cloud session, no Chrome). Each other stage was run by hand on 2026-12-13 and passed:
  - `bin/app-map --check`
  - `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 4290 examples, 0 failures, 63 pending (Azurite/Chrome)
  - `bin/rubocop`
  - `bin/lint`
  - `bundle exec brakeman -q --no-pager`
  - `yarn test`
  - `bin/changed-lines-coverage --only ruby --base origin/main`: 92/92 lines, 17/17 branches
  - `bin/tests-accompany-code`

  The new specs passed under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. System specs and Playwright: `CI gate` is the proof.
- Files:
  - Code: `app/mailers/trophy_beaten_mailer.rb` (new), `app/views/trophy_beaten_mailer/record_beaten.{html,text}.erb` (new), `app/jobs/trophy_beaten_notice_job.rb`, `app/models/concerns/email_preferences.rb`, `app/controllers/unsubscribes_controller.rb`, `docs/app_map.yml`
  - Specs: `spec/mailers/trophy_beaten_mailer_spec.rb` (new), `spec/requests/trophy_beaten_notified_at_privacy_spec.rb` (new), `spec/jobs/trophy_beaten_notice_job_spec.rb`, `spec/requests/one_click_unsubscribe_spec.rb`, `spec/models/email_preferences_spec.rb`
- Criteria:
  1. Covered by "names the species, category and both measurements and links to the Trophy Case" and "uses pounds for a weight record" in the mailer spec.
  2. Covered by "carries no angler name and no location of either catch", plus "never loads either spot or the new holder" (no SQL on `spots` while rendering).
  3. Covered by "carries the typed unsubscribe link and headers".
  4. Covered by "a trophy_beaten link names the trophy notices and opts out of that type only" in one_click_unsubscribe_spec.
  5. Covered by "sends no email to a member who opted out" and "an opted-out member's cap is not used" in the job spec. The order follows the design: the `trophy_beaten` opt-out returns before the cap claim, and `email_enrolled: false` still claims the cap.
  6. Covered by "job args and log line carry ids only": it checks the notice job args and the MailDeliveryJob args (GlobalID) under a real StructuredLog logger. Also "a Sentry event from a failed delivery carries no address".
- Privacy items from the S2F-032 audit:
  - No coordinates or spot name: criterion 2 spec.
  - The new holder is not named at all.
  - `trophy_beaten_notified_at` never appears on a profile (own or someone else's), `/me/edit`, `/profiles`, `/trophies` or `/trophies/:id`, and the `.json` versions of those pages answer 406: `spec/requests/trophy_beaten_notified_at_privacy_spec.rb`.
  - No page renders `User#as_json`, so I did not change User serialization.
- For the reviewer:
  - The job now writes one structured log line `{event: 'trophy_beaten_notice', trophy_id, channel: 'email', outcome: 'queued'|'opted_out'}`. It is new; the card's criterion 6 implies a log line.
  - S2F-032's spec "claims the cap but sends nothing until a delivery channel is added" was replaced by "emails the previous holder, by record ids only, and claims the cap", because sending is now the intended behaviour.
  - `spec/models/email_preferences_spec.rb` pinned `TYPES == %w[winback]`. It now pins `%w[winback trophy_beaten]`; the card adds the type on purpose.
  - The flag `trophy_beaten_notice` was not touched (DEFERRED). `config/mutation.yml` and `.github` were not edited. No new cards.

## Review
- History: round 1 (this one).

Verdict: approve

Range reviewed: the card's own commit only, `git diff 4d7b53e bf4e7e7` (4d7b53e = merge of origin/main aff2044 into S2F-032's 0358f03). `CI gate` on bf4e7e7: success (all 30 check runs completed, success).

Findings: none.

Checked:
- AC1-6 each have the named spec and each would fail without the change (mailer and type do not exist before it; the opt-out/cap specs kill removal of either the pre-claim `email_opt_outs` return or the `email_type_enabled?` branch).
- Privacy: the mailer reads only `trophy.category`, `trophy.fish.name`, `trophy.value` and the previous catch's measurement; no spot, city, coordinates, `location_label` or new-holder user. Spec covers names, spot fields, raw/rounded/display coordinates and spot/profile/catch URLs; a SQL counter shows no `spots` load. Link is `/trophies`, not `/trophies/:id`. `trophy_beaten_notified_at` is not rendered or serialized (new guard spec; JSON formats answer 406).
- Opt-out: `trophy_beaten` added to `EmailPreferences::TYPES` and `TYPE_DESCRIPTIONS`; `unsubscribable(recipient, type: :trophy_beaten)` before `mail` gives the typed signed link and both RFC 8058 headers (spec asserts the token resolves to the holder, and that the typed link survives `signed_unsubscribe` off).
- Cap order matches the card's design decision: a `trophy_beaten` opt-out returns before `cap_claimed?`; `email_enrolled: false` claims the cap (push, S2F-034) and only skips the email. Both cases pinned.
- Job args stay `[trophy_id, previous_catch_id]`; the mail job holds GlobalIDs; the log line keys are `event, trophy_id, channel, outcome` (plus StructuredLog's envelope); spec checks no email or display name in args, log or Sentry extras.
- Edits to existing specs are justified: S2F-032's "claims the cap but sends nothing" pinned the absence of delivery that this card is meant to add, and is replaced by a stronger spec (enqueued mail with exact records + cap claimed + no Sentry); the `TYPES` pin moves to `%w[winback trophy_beaten]` as the card requires. Nothing deleted, skipped or loosened.
- Flag `trophy_beaten_notice` untouched; no `.github/`, `script/ci/`, `bin/ci-*` or `config/mutation.yml` change; no migration; app map lists the mailer, views and both new specs and updates `trophies` and `email_broadcasts` notes.

Optional:
- `spec/mailers/trophy_beaten_mailer_spec.rb` "never loads either spot or the new holder" counts only `FROM "spots"` queries; the new-holder half is covered only by the content assertions. Either rename or also assert no `users` load for the new holder's id.
- `spec/requests/trophy_beaten_notified_at_privacy_spec.rb` is a guard that passes without this diff (requested by the orchestrator's privacy note), fine as an invariant pin.
- If a previous catch's measurement were later nulled, `measure` would render "-inch"; the S2F-032 re-check makes this unlikely.

Review-only principles: 1 ok; 2 n/a; 3 n/a (no disables); 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok (one guard spec noted under Optional); 10 ok (notice goes only to the displaced holder; Block rule enforced upstream in S2F-032's TrophyBeatenNotice, no new view of content); 11 n/a (email, no app UI); 12 ok (fixture names only).

## QA
- History: round 1 (this one), on bf4e7e7 (+ QA test-only commit bd39e2f, pushed).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Subject, body line, filled "See the Trophy Case" button to `<mailer_site_url>/trophies`; "pound" for weight | pass | `trophy_beaten_mailer_spec.rb` "names the species, category and both measurements and links to the Trophy Case", "uses pounds for a weight record"; QA added "rounds a measurement to one decimal". Hand mutants killed: `/trophies/:id` link, link without mailer_site_url host, `pound`->`lb`, `Heaviest`->other, no `strip_insignificant_zeros`, and `precision: 2` (survived until the QA spec). Read-only render on seeded QA public bass catch (unsaved Trophy, perform_deliveries off, 0 deliveries): "Your 19.3-inch largemouth bass record was just beaten" / "A 21-inch largemouth bass now holds the Longest Largemouth Bass trophy..."; weight: "Your 5-pound ... A 5.5-pound ... Heaviest Largemouth Bass". Shared mailer layout applied. Mobile 375px screenshot `/tmp/qa033/out/length_mobile.png`: fits, button and footer visible. |
| 2 | No new-holder name, no spot/city/state/coords of either catch | pass | "carries no angler name and no location of either catch" + "never loads either spot or the new holder"; hand mutants that render `previous_catch.spot&.location_label` or `trophy.catch.user.display_name` fail them. Seeded render: none of QA Angler's name/email, QA Public Pier name, St. Petersburg/FL label, raw or display coords appear. |
| 3 | Typed footer link `/unsubscribe?token=<A>&type=trophy_beaten`, `List-Unsubscribe`, `List-Unsubscribe-Post: List-Unsubscribe=One-Click` | pass | "carries the typed unsubscribe link and headers" (+ "with signed_unsubscribe off"); mutants removing `type:` or the whole `unsubscribable` call fail both. Seeded render shows both headers with `type=trophy_beaten`. |
| 4 | Signed-out page names "notices when another angler beats your trophy record"; confirming adds only `trophy_beaten`, keeps `email_enrolled` and `winback` | pass | `one_click_unsubscribe_spec.rb` "a trophy_beaten link names the trophy notices and opts out of that type only" (RFC one-click POST); QA added "a trophy_beaten link's own Unsubscribe button opts out of that type only" (follows the page's form action, kills a form that drops `type`). Removing the TYPE_DESCRIPTIONS entry fails 2 specs. Manual: dev server on :3047, signed-out GET with QA Friend's token shows the sentence and a form posting `type=trophy_beaten` (`/tmp/qa033/out/unsubscribe_mobile.png`, 375px); bogus token -> 404. POST not exercised against the shared dev DB (spec covers it). |
| 5 | Opted out of `trophy_beaten` or `email_enrolled: false` -> no email; type opt-out leaves `trophy_beaten_notified_at` unchanged | pass | `trophy_beaten_notice_job_spec.rb` "sends no email to a member who opted out", "an opted-out member's cap is not used", "a member with all email off still uses the cap". Mutants: dropping the pre-claim opt-out return fails "cap is not used"; `email_type_enabled?` -> `true` fails "sends no email" and the skipped-log spec. Flag: "sends nothing with the flag off for the previous holder" (no mail, cap untouched); flag on is the test default. |
| 6 | No email address in job args, JSON log line or Sentry event | pass | "job args and log line carry ids only" (notice args `[trophy_id, catch_id]`, MailDeliveryJob GlobalIDs, real StructuredLog line with fixed key set), "logs a skipped email without the address", "a Sentry event from a failed delivery carries no address". Mutants: email added to log line fails 2; `TrophyBeatenMailer.with(to: email)` fails 3. |

Other checks:
- SPEC_CLOCK utc-midnight, month-end, year-end, leap-day and 2027-03-14T02:30-04:00 (DST): 54/54 pass on the card's five spec files; QA specs also pass under leap-day/year-end. Every dated spec freezes or travels the clock.
- PR gates on bf4e7e7: CI gate, RSpec (incl. changed-lines step), Tests accompany code, Mutants 1-4/4 all success. Diff touches no `config/mutation.yml` subject, so no `bin/mutation-test` run needed.
- `bin/verify` (bd39e2f): app-map OK; rspec 4573 examples, 281 failures, all `spec/system/**` (ChromeDriver 147 vs Chrome 158 in this cloud session: SessionNotCreatedError), 0 non-system failures; verify stops there, so run by hand and green: `bin/rubocop`, `bin/lint`, `bundle exec brakeman -q --no-pager`, `yarn test`, `bin/test-hygiene`. System specs not run locally: CI gate on the new head is the proof.
- Notes (not blocking): card frontmatter `branch:` says `card/S2F-033-trophy-beaten-email` but the PR branch is `claude/s2f-033-trophy-beaten-email`. Dev seed DB has no trophies, so the render used an unsaved Trophy on the seeded catch.
- Test-only commit pushed (bd39e2f): orchestrator should re-score risk on the new head.

Verdict: pass

## Risk
- History: round 1 (this one), on bd39e2f.

Verdict: auto_merge
Tier: medium, 17 structural points (+5 jobs_mail, +12 size), 12 files, 475 lines. Scored with `--base 4d7b53e` (the merge of origin/main into S2F-032), not origin/main, so only this card's own diff counts.
Coverage: changed-line coverage 100.0% (36/36), tier needs 90%. Full non-system `bin/rspec` (system excluded: no Chrome in this session): 4292 examples, 0 failures, 63 pending. `yarn test:coverage`: 100% (647/647 lines).
CI: `CI gate` on bd39e2f completed, success; all 30 check runs success, including RSpec (system), Playwright e2e and Mutants 1-4/4.
Gaps: none (0).
Hard stops: none.
Sanity check: no raise. New email type ships with its typed one-click opt-out, and the mailer never reads spots, coordinates or the new holder. Flag `trophy_beaten_notice` untouched (off).

## Privacy
- 2026-12-13 privacy-auditor at bd39e2f (diff 4d7b53e..bd39e2f): PASS; all S2F-032 asks met (holder not named at all). 1 LOW, no action now: mail renders later via deliver_later without re-checking Trophy.visible, so a record reported in between still shows its measurement (no person or place). Candidate follow-up.

## Conflicts
History: round 1 (2026-12-13, release batch B).

- Batch B chain (2026-12-13): 270 <- origin/main 15f0144; 274 <- new 270; 275 <- new 274; 280 <- new 275; 281 <- new 280. Merge commits only, no rebase, no force-push. No head changes config/mutation.yml or .github/ relative to main.
- Merge: `git merge` new S2F-036 head 8eafcc7 (main 15f0144 + S2F-031/032/036) into claude/s2f-033-trophy-beaten-email. Conflicted: docs/app_map.yml (email/unsubscribe feature notes): main (S2F-011) added "The result links 'Manage email settings' to /me/edit"; this card added the "Types: winback, trophy_beaten" note. Kept both, main's first. email_preferences.rb, unsubscribes_controller.rb and their specs auto-merged: TYPES = %w[winback trophy_beaten]; main's /me/edit settings switch still covers winback only (trophy setting is S2F-035).
- Local checks: bin/app-map --check OK; bin/rubocop --force-exclusion (changed Ruby files) 0 offenses; `bin/spec-for --no-system` for app_map.yml + unsubscribes_controller, email_preferences, trophy_beaten_mailer, trophy_beaten_notice_job: 270 examples, 0 failures. Chain run on the 281 head: 2324 examples, 0 failures. No bin/verify (cloud session).
- Catch-up: not clean. Old base aff20441215a2679e06169c9fe2bfca13073288a, old head bd39e2f, new main 15f014443593c20a35c70fd41a43b2640842e1d0, new head 59eb8a3f737fcacb1e6514f2314fe4bf7d8a42c5. Merge had a conflict; main changed email_preferences.rb, its spec, one_click_unsubscribe_spec.rb and app_map.yml (all in the card's diff); the diff now also carries S2F-036's admin files.

Verdict: resolved
- CI gate on 59eb8a3: success.

## Review
History: earlier rounds approved the card code; this round (2026-12-13) re-reviews the batch-B catch-up merge only.

Verdict: approve
Range: old base aff2044 / old head bd39e2f -> new main 15f0144 / new head 59eb8a3 (merge bd39e2f + 8eafcc7). Not a clean catch-up, so no diff-identity shortcut. Reviewed the merge resolution.
- `git merge-tree` of the two parents differs from 59eb8a3 only in docs/app_map.yml. email_preferences.rb, unsubscribes_controller.rb and their specs match git's automatic merge. The next merge (c1ec2f6, S2F-034) was clean and identical to its automatic merge.
- docs/app_map.yml (email feature notes): main's "Manage email settings" sentence comes first, then the card's "Types: winback and trophy_beaten" note. Both are kept and nothing from main was dropped.
- Gate files: `git diff --name-only origin/main c1ec2f6` touches none of config/mutation.yml, .github/, script/ci/ or bin/ci-*.
- trophy_beaten is in TYPES but its switch is not shipped yet (S2F-035), and with FEATURE_TROPHY_BEATEN_NOTICE unset (off outside test, lib/feature_flag.rb) nothing reaches users:
  - /me/edit renders only the winback switch.
  - `email_preferences=` changes only keys that are submitted, so a winback-only form never changes trophy_beaten.
  - TrophyBeatenNotice does not enqueue while the flag is off for the previous holder (app/services/trophy_beaten_notice.rb:69).
  - The job checks the flag again before it claims the cap and before it sends any email or push (app/jobs/trophy_beaten_notice_job.rb:37).
  - The admin "Trophy notices" section is behind the same flag.
- Signed unsubscribe with type=trophy_beaten works: GET shows "notices when another angler beats your trophy record" and writes nothing. POST calls `opt_out_of_email!('trophy_beaten')`, opts out of that type only, and leaves winback and all-email alone.
- Migration 20261213110000 is still additive and the newest.
- CI gate: success on 59eb8a3 and c1ec2f6.
Findings: none.
Optional: after a trophy_beaten opt-out, the result page's "Manage email settings" link goes to /me/edit, which has no trophy_beaten switch until S2F-035 ships, so a member cannot opt back in from there. It does not matter while the flag is off. Ship S2F-035 before or with turning the flag on.
Review-only principles: 1 ok, 2 n/a, 3 ok (no new disables), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 ok (Block re-checked in the job), 11 n/a, 12 ok.

## Release

2026-12-13: batch B (trophy "record beaten" chain), merged with merge commits; merge sha 4610e6a; final main 78140427714df646fe4181d55cf434307ed8a8f4. Rollback target Heroku v148 (15f014443593c20a35c70fd41a43b2640842e1d0). Status: deploying.

Release verified (release-watcher): Heroku v149 (7814042) released 2026-12-13T22:11:07Z, previous v148 (15f0144); gate run 49170806122 (Post-deploy gate 7814042) success; Sentry watch healthy (ended 2026-12-13T22:43:56Z); monitor.yml no red run after release. Covers batch B. Status: released.
