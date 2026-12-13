---
id: S2F-033
title: The previous holder gets a "Your 24-inch walleye record was just beaten" email with a one-click opt-out
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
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
