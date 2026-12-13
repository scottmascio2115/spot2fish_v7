---
id: S2F-022
title: /admin/engagement shows how many welcome-back cards were shown and how many led to a catch or spot within 7 days
status: released               # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/low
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

## Review
Round 1 (2026-12-13), diff `git diff 093292e b625729` (merge-base = main 093292e, head b6257299). CI gate on b6257299: completed / success.

Verdict: approve

Findings: none blocking.

- AC1-5 each have a named spec that fails without the change (method absent); 5 examples re-run green locally. Edge cases covered: 30-day inclusive edge, 7-day inclusive edge, +1s outside, event at the moment of seeing excluded, events only before seeing excluded, shown 40 days ago with in-window activity excluded, 0 shown -> 0.0.
- `AnglerActivity.anglers` instead of `winback_anglers`: acceptable. It is exactly the population the card names (`User.real.where(official: false)`), it is the single definition S2F-002 actually landed, and `AnglerActivity.events` filters to the same population, so shown and converted agree. Card intent met; not a deviation in behaviour.
- Flag gating: `FeatureFlag.enabled?(:welcome_back, current_user)` wraps the section and the only call to `welcome_back_stats`; flag-off example proves the method is never called. Admin auth unchanged (`Admin::BaseController`), non-admin redirect asserted.
- Counts only: three numbers, no names/emails/links; spec asserts absence of names, emails, profile paths and any `a, table, tr, li`.
- Queries: one `pick` with `COUNT(DISTINCT)` + `FILTER (WHERE EXISTS ...)`; constant-count spec (2 vs 22 shown anglers, <= 2). SQL interpolation via `format` uses only our own relation's `to_sql`, no user input.
- app_map: admin summary updated; no new files.

Optional:
- `app/services/admin_metrics.rb` `welcome_back_counts`: `30.days.ago` uses wall clock while `@since`/`DEFAULT_DAYS` exist; fine for an admin snapshot, just noting the window is fixed at 30 regardless of the `days:` param (matches the card's label).

Review-only principles: 1 ok (counts only, no coordinates); 2 n/a (admin-only surface); 3 ok (no new disables); 4 n/a; 5 n/a (no form); 6 n/a (not feed code); 7 ok (aggregation in AdminMetrics); 8 n/a (no backfill/migration); 9 ok (specs fail without the method; the flag-off spy uses and_call_original on the collaborator, not a stub of the thing under test); 10 n/a (no new way to see or act on content); 11 n/a (admin metric tile in existing grid, request spec only, no new system spec surface); 12 ok (fixture names/emails are fake test data, none in commits/PR text).

## QA
History: round 1 (2026-12-13) pass on b625729.

Round 1 (2026-12-13), worktree /home/user/wt/S2F-022, head b6257299 (no test commits pushed). CI gate on b6257299: success (incl. RSpec (system), Playwright e2e, Tests accompany code, mutation shards).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Shown (last 30 days) = 2 for 3/10/40 days | pass | `spec/services/admin_metrics_spec.rb` "#welcome_back_stats counts anglers shown the card in the last 30 days" (also 30d inclusive edge, 30d+1min excluded). Mutants `31.days`/`29.days` each fail it. |
| 2 | Catch +2d / spot +6d convert; +9d and before-only don't; Conversion % 1dp, 0.0 when none | pass | "...counts a catch or saved spot within 7 days of seeing the card" (7 shown, 3 converted, 42.9; empty -> 0.0). Mutants `>`->`>=`, `<=`->`<`, `'8 days'`, dropping the lower bound, swapping percentage_of args: each fails a spec. |
| 3 | Smoke-test and official accounts left out | pass | "...leaves out smoke-test and official accounts" (smoke, official, founder each with in-window catch + save). Mutants `User.real` and `User` as population fail it. |
| 4 | Section on /admin/engagement only with flag on; counts only; flag off: absent, no queries; non-admin redirected | pass | `spec/requests/admin_spec.rb` "the engagement page shows welcome-back card counts only when welcome_back is on"; mutant replacing the FeatureFlag check with `true` fails it. Manual: dev server PORT 3022, admin dev login, FEATURE_WELCOME_BACK=on shows 2 / 1 / 50.0% (desktop + 390px mobile), screenshots /tmp/s2f022_qa/engagement-on-desktop.png, /tmp/s2f022_qa/engagement-on-mobile.png; =off section absent (/tmp/s2f022_qa/engagement-off-*.png) and dev log shows no welcome-back SQL for those loads; non-admin -> /, signed out -> /users/sign_in. |
| 5 | At most 2 queries, constant | pass | "...runs a constant number of queries" (2 vs 22 shown anglers; actual 1 query, a single `pick`). |

- Clock: specs freeze time (`travel_to` 2026-12-09 12:00); card spec files green under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day and 2027-03-14T02:30-05:00.
- Mutation: admin_metrics.rb is not in config/mutation.yml; 11 hand mutants tried, 10 killed. Survivor `COUNT(DISTINCT users.id)` -> `COUNT(users.id)` in the FILTER is equivalent (base relation is plain `users`, no joins, so rows are already distinct users).
- Cloud session, bin/verify stages by hand, all exit 0: `bin/app-map --check`, `bin/rspec` excluding spec/system (4170 examples, 0 failures, 62 pending), `bin/changed-lines-coverage --only ruby`, `bin/tests-accompany-code`, `bin/rubocop` (688 files, no offenses), `bin/lint`, `bundle exec brakeman` (0 warnings), `yarn test` (292 passed). Not run here: system specs (CI `RSpec (system)` green on b6257299).
- Note, not blocking: the 30-day window is fixed and ignores the page's `days:` param, as the card's label says.

Verdict: pass

## Risk

Verdict: auto_merge
Tier: low (11 structural points: +5 admin, +6 size; 5 files, 202 lines). Head b625729.
Coverage: changed-line 100.0% (7/7), tier needs 80%. Vitest lines 100%.
Local `bin/rspec` excluding system specs: 4170 examples, 0 failures (system specs not runnable here; CI gate covers them).
CI gate: completed/success on b625729.
Hard stops: none.
Gaps: 0.
History: round 1 only.

## Privacy
- 2026-12-13 privacy-auditor at b625729: pass, 0 findings (aggregate counts only, admin-only, no spot columns read).

## Visual
Round 1 (2026-12-13), main 093292e vs branch b625729, own worktree, scratch DB `spot2fish_visual_s2f_022` (seeded), port 3172, desktop (Desktop Chrome 1280) + mobile (Pixel 7 412). Two comparison runs per flag state. Admin-only extra page captured by an untracked scratch spec (the stock `VISUAL_PATHS` sign in as a non-admin, who is redirected).

- Flag off (`FEATURE_WELCOME_BACK=off`): default list (/, /discover, /feed?seed=1&at=..., /spots, /catches, /trophies, /trips, /profiles, /me/edit, /admin) + /admin/engagement, both viewports: identical to main except below.
  - /profiles mobile, both runs: **noise**. Same cards, different order (AnglerRanker uses the per-login `RankingSeed` from `current_sign_in_at`, new on every dev login); the branch does not touch profiles. Desktop passed within tolerance.
- Flag on (`FEATURE_WELCOME_BACK=on`): /admin and /admin/engagement, both viewports. /admin identical. /admin/engagement differs in both runs:
  - **intended** (AC4: "a 'Welcome-back card' section shows the three numbers; counts only"). Pure insertion after "Recent sign-ins" (+204 px desktop, +340 px mobile); pixel check: everything above is identical, and everything below is identical once shifted (desktop main column, mobile full width). Section: heading, `admin-metric-grid` of 3 tiles (Shown (last 30 days) 0, Logged within 7 days 0, Conversion % 0.0%), hint text. Matches the existing sign-in tiles' card style, type scale and spacing; on mobile it wraps 2+1 like the sign-in grid, no overflow or horizontal scroll, no clipping. Seed data has no `welcome_back_seen_at`, so values are zeros.
- Screenshots: /home/user/wt/vis-s2f022/on-run2/*-admin-engagement-{desktop,mobile}/admin-admin-engagement-{expected,actual,diff}.png; /home/user/wt/vis-s2f022/off-run2/visual-angler-angler-profiles-mobile/profiles-{expected,actual,diff}.png.

Verdict: pass

## Conflicts

- 2026-12-13: merged origin/main f989d76 into the branch. No conflicts.
  - Overlapping file: `docs/app_map.yml`. On main, S2F-023 added the crew-count notes for welcome-back, plus content-moderation globs/notes and email-unsubscribe notes. This branch adds a sentence about the engagement page's "Welcome-back card" to the `admin` summary. Git merged the separate hunks automatically and both sides' text is kept.
  - Card diff is unchanged apart from `index` lines and one hunk header offset in `docs/app_map.yml` (@@ -496 became @@ -510).
  - Re-verified in a cloud session: `bin/app-map --check` OK; `bin/rubocop` (696 files, no offenses); card Verify specs (`spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`: 65 examples, 0 failures); `bin/rspec` excluding spec/system (4195 passed, 0 failed, 63 pending). System specs were not run by hand. `CI gate` on c55b34e: success.
  - Verdict: resolved
  - Catch-up: not clean (old base 093292e, old head b625729, new main f989d76, new head c55b34e). Reason: main changed `docs/app_map.yml` since the old base, and that file is in the card's diff.
- 2026-12-13: merged origin/main 4a3583a (S2F-011, #265) into the branch. No conflicts.
  - Overlapping file: `docs/app_map.yml`. Main (S2F-011) extended the profiles summary/notes for the Emails switch and added `spec/requests/email_preferences_settings_qa_spec.rb` to email-unsubscribe specs. This branch adds the "Welcome-back card" sentence to the `admin` summary. Separate hunks; git merged them and both sides' text is kept.
  - Card diff is unchanged apart from `index` lines and one hunk header offset in `docs/app_map.yml` (@@ -510 became @@ -517).
  - Re-verified in a cloud session: `bin/app-map --check` OK; `bin/rubocop` (697 files, no offenses); `bin/rspec` excluding spec/system (4280 examples, 0 failures, 63 pending; includes the card's Verify specs). System specs were not run by hand. `CI gate` on 16f4804: success.
  - Verdict: resolved
  - Catch-up: not clean (old base f989d76, old head c55b34e, new main 4a3583a, new head 16f4804). Reason: main changed `docs/app_map.yml` since the old base, and that file is in the card's diff.
- 2026-12-13: merged origin/main 05de6ea (#284, showcase copy change) into the branch. No conflicts.
  - Main changed only `app/views/agentic_flows/_autopilot.html.erb`, which is not in the card's diff. No files overlap.
  - Card diff is identical apart from `index` lines (`git diff 4a3583a 16f4804` vs `git diff 05de6ea 2922127`). Nothing re-run by hand because the catch-up is clean. `CI gate` on 2922127: success.
  - Verdict: resolved
  - Catch-up: clean (old base 4a3583a, old head 16f4804, new main 05de6ea, new head 2922127).

## Release
- 2026-12-13 releaser: squash-merged PR 272 (head 2922127) as 63b5b603a1adc450db7a5ab04c5056d752f96fb0. Previous release: v145 (05de6eade1448dd7514cbf732ee071d98ab28401), rollback target. No schema, flag welcome_back left unset (off). Re-checked QA pass, Privacy and Visual pass, CI gate success on 2922127, hard_stops empty (bin/risk-score), mergeable clean, up to date with main. Local risk-score showed more_tests only from stale coverage data (0/22); the card's Risk records 7/7 at b625729 and the clean catch-up left the diff identical.
- 2026-12-13 release-watcher: Status: released. Merge 63b5b603a1adc450db7a5ab04c5056d752f96fb0 released as Heroku v146 at 2026-12-13T19:32:30Z (previous v145, 05de6ea, rollback target, not used). Post-deploy gate run 49153892109 (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49153892109): success. Sentry watch 30 min, 16 checks: healthy, ended 2026-12-13T20:03:12Z. monitor.yml: no run after release, none red. Flag welcome_back untouched (off).
