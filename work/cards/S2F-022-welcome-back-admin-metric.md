---
id: S2F-022
title: /admin/engagement shows how many welcome-back cards were shown and how many led to a catch or spot within 7 days
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-008             # the work/ideas.md entry this came from
branch: card/S2F-022-welcome-back-admin-metric
depends_on: [S2F-020, S2F-002]
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: welcome_back      # same flag as the card it measures
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-002, S2F-013, S2F-004] # both edit app/services/admin_metrics.rb, spec/services/admin_metrics_spec.rb, app/views/admin/analytics/engagement.html.erb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [admin, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 272
---

## Why
The strategy requires every feature card to name the number it moves and how an admin sees it
(`work/strategy.md`, "Measurable"), and the 4-week kill rule needs to know whether the welcome-back card
(S2F-021, flag `welcome_back`) is used. S2F-002's "Came back" series shows returns overall; this adds the
smallest metric specific to the card: how many anglers saw it and how many logged a catch or saved a spot
within 7 days of seeing it.

## Acceptance criteria

1. Given real anglers whose `welcome_back_seen_at` is 3, 10 and 40 days ago, then
   `AdminMetrics#welcome_back_stats['Shown (last 30 days)']` is 2.
   Verify: spec/services/admin_metrics_spec.rb "#welcome_back_stats counts anglers shown the card in the last 30 days"
2. Of those shown in the last 30 days, an angler who logged a catch 2 days after `welcome_back_seen_at` and an
   angler who saved a spot 6 days after count as converted; one whose next activity came 9 days after, or only
   before seeing it, does not. `welcome_back_stats['Logged within 7 days']` reflects that, and
   `['Conversion %']` is converted / shown rounded to one decimal (0.0 when none shown).
   Verify: spec/services/admin_metrics_spec.rb "#welcome_back_stats counts a catch or saved spot within 7 days of seeing the card"
3. Smoke-test accounts and official accounts are left out of every count.
   Verify: spec/services/admin_metrics_spec.rb "#welcome_back_stats leaves out smoke-test and official accounts"
4. When an admin opens /admin/engagement with `welcome_back` on, a "Welcome-back card" section shows the three
   numbers; counts only, no names or emails. With the flag off, the section is absent and its queries don't run.
   A non-admin is still redirected.
   Verify: spec/requests/admin_spec.rb "the engagement page shows welcome-back card counts only when welcome_back is on"
5. `welcome_back_stats` runs a fixed number of queries (at most 2) regardless of how many anglers saw the card.
   Verify: spec/services/admin_metrics_spec.rb "#welcome_back_stats runs a constant number of queries"

## Design decisions

- `AdminMetrics#welcome_back_stats` returns an ordered hash
  `{ 'Shown (last 30 days)' => n, 'Logged within 7 days' => m, 'Conversion %' => pct }`.
- Population: S2F-002's `winback_anglers` (`User.real.where(official: false)`).
- Shown = population with `welcome_back_seen_at >= 30.days.ago`.
- Converted = shown anglers with an `AnglerActivity.events` row where
  `events.created_at > users.welcome_back_seen_at AND events.created_at <= users.welcome_back_seen_at + interval '7 days'`,
  one `COUNT(DISTINCT users.id)` with an `EXISTS` subquery. `Conversion %` via the existing `percentage_of`.
- Known approximation, documented in a comment: `welcome_back_seen_at` holds only the latest showing per angler,
  so an angler welcomed twice in 30 days counts once. Acceptable at this scale.
- View: a section on `app/views/admin/analytics/engagement.html.erb` after the existing snapshot, titled
  "Welcome-back card", an `admin-metric-grid` of the three values, hint "Anglers back after 30+ quiet days who
  saw the feed card, and how many logged a catch or saved a spot within a week." Wrapped in
  `FeatureFlag.enabled?(:welcome_back, current_user)`.
- Judge: overlaps add S2F-013 (also edits `app/services/admin_metrics.rb` and `app/views/admin/analytics/engagement.html.erb`).
- Judge: `depends_on` S2F-002 means its metrics half (`AnglerActivity`, `winback_anglers`); the engagement relabel may land in S2F-002's split-off view card, so rebase onto whichever is merged.

## Out of scope
- Click tracking on the card's buttons or dismiss.
- Per-angler lists or drill-downs.
- Charts over time (a series would need a shown-events table; not in this slice).

## Notes for the developer
- Files: `app/services/admin_metrics.rb`, `app/views/admin/analytics/engagement.html.erb`,
  `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`. All already mapped to the `admin` feature;
  update its summary to mention the welcome-back stats.
- Start after S2F-002 merges (it adds `AnglerActivity`, `winback_anglers` and relabels the engagement snapshot in
  the same view); rebase onto it.
- Invariants: counts only (operations rule); `Admin::BaseController` gates auth; prosopite.
- Use `travel_to` and explicit timestamps in specs.

## Log
- 2026-12-12 refiner: created
- 2026-12-12 judge: approve (overlaps filled: S2F-013)
- 2026-12-12 judge: approval stands; depends_on still valid after the S2F-002 split (metrics half kept the id). Overlaps: added S2F-004 (engagement view relabel moved there).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/272 (branch `claude/s2f-022-welcome-back-admin-metric`, head b6257299f20d6e2033763ce21cc7022119198cbb; the orchestrator named the branch, not the card's `card/...`)
- bin/verify: cloud session, stages run by hand on 2026-12-13, all exit 0: `bin/app-map --check`, `bin/rspec` without `spec/system` (4170 examples, 0 failures, 62 pending), `bin/rubocop` (688 files, no offenses), `bin/lint` (ERB lint, ESLint, tsc, migration guard), `bundle exec brakeman` (0 warnings), `yarn test` (292 passed). Not run here: system specs and Playwright (Chrome not available); `CI gate` is the proof for those. Also `bin/changed-lines-coverage --only ruby` 7/7, `bin/tests-accompany-code` pass; new specs green under `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day.
- Files: `app/services/admin_metrics.rb`, `app/views/admin/analytics/engagement.html.erb`, `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `docs/app_map.yml` (admin summary).
- For the reviewer:
  - `winback_anglers` does not exist on main; S2F-002 landed the population as `AnglerActivity.anglers` (`User.real.where(official: false)`), so that is what is used.
  - One query: `pick` of `COUNT(DISTINCT users.id)` and `COUNT(DISTINCT users.id) FILTER (WHERE EXISTS (...AnglerActivity.events...))` (SQL in `WELCOME_BACK_CONVERTED_SQL`; the events SQL is our own relation, no user input). The spec asserts the count is constant and <= 2.
  - Window edges: shown = `welcome_back_seen_at >= 30.days.ago` (inclusive); converted = event strictly after seeing and at most 7 days after (inclusive), each edge tested.
  - Conversion % is shown as e.g. `50.0%` (Float values get a `%`); the approximation comment (latest showing only) is on the method.
  - Section has `id="welcome-back"`, sits after "Recent sign-ins"; flag-off example proves the method is never called.
