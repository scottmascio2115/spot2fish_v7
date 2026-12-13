---
id: S2F-036
title: /admin shows how many members got a trophy-record notice in the last 7 days and how many logged a catch or spot after it
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-009             # the work/ideas.md entry this came from
branch: card/S2F-036-trophy-notice-admin-metric
depends_on: [S2F-032]   # S2F-032 writes users.trophy_beaten_notified_at (column from S2F-031) when a notice is delivered
touches_schema: false   # reads an existing column; no migration
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: trophy_beaten_notice  # same flag as the notices it measures; the section and its queries are skipped when off
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-013, S2F-022, S2F-004]  # S2F-013: admin_metrics.rb + admin/dashboard/index.html.erb; S2F-022: admin_metrics.rb + admin_metrics_spec.rb; S2F-004: admin/dashboard/index.html.erb + admin_spec.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [admin, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
The strategy's "Measurable" rule asks every feature to name the number it moves and show it on `/admin`. I-009's
trophy notices (S2F-032 to S2F-035) are meant to move weekly active anglers through behaviour 2, "an angler comes
back between trips". Nothing on `/admin` shows whether they do. This card adds the smallest metric that does: how
many members were notified in the last 7 days and how many of them logged a catch or saved a spot after their
notice. The 4-week kill rule reads it too.

## Acceptance criteria

1. Given real anglers whose `trophy_beaten_notified_at` is 1, 6 and 9 days ago and one with `NULL`,
   `AdminMetrics#trophy_notice_stats['Notified (last 7 days)']` is 2.
   Verify: `spec/services/admin_metrics_spec.rb` "#trophy_notice_stats counts members notified in the last 7 days"
2. Of those notified in the last 7 days, a member who logged a catch after their `trophy_beaten_notified_at` and
   one who saved a spot after it count as came back; one whose only activity is before the notice does not.
   `['Came back after notice']` reflects that, and `['Came back %']` is came back / notified rounded to one decimal
   (0.0 when none notified).
   Verify: `spec/services/admin_metrics_spec.rb` "#trophy_notice_stats counts a catch or saved spot after the notice"
3. Smoke-test accounts and official accounts are left out of every count.
   Verify: `spec/services/admin_metrics_spec.rb` "#trophy_notice_stats leaves out smoke-test and official accounts"
4. When an admin opens `/admin` with `trophy_beaten_notice` on for them, a "Trophy notices" section shows the three
   numbers, counts only, with no names, emails or links to anglers. With the flag off, the section is absent and
   `trophy_notice_stats` is not called. A non-admin is still redirected.
   Verify: `spec/requests/admin_spec.rb` "the dashboard shows trophy notice counts only when trophy_beaten_notice is on"
5. `trophy_notice_stats` runs a fixed number of queries (at most 2) however many members were notified.
   Verify: `spec/services/admin_metrics_spec.rb` "#trophy_notice_stats runs a constant number of queries"

## Design decisions

- `AdminMetrics#trophy_notice_stats` returns an ordered hash
  `{ 'Notified (last 7 days)' => n, 'Came back after notice' => m, 'Came back %' => pct }`, in the Win-back block of
  `app/services/admin_metrics.rb`, modelled on S2F-022's `welcome_back_stats`.
- Population: `AnglerActivity.anglers` (`User.real.where(official: false)`), the same anglers every win-back metric
  counts.
- Notified = population with `trophy_beaten_notified_at >= 7.days.ago`. The column is written only when a notice is
  delivered (S2F-032's claim), so it is one row per recipient; an opted-out member never claims, so is never counted.
- Came back = notified members with an `AnglerActivity.events` row where
  `events.created_at > users.trophy_beaten_notified_at`: one `COUNT(DISTINCT users.id)` with an `EXISTS` subquery.
  No upper bound: the 7-day window already bounds it. `Came back %` via the existing `percentage_of`.
- Known approximation, documented in a comment: the column holds only the latest notice per member, so a member
  notified twice in 7 days counts once, measured from the later notice. Acceptable at this scale; no events table.
- View: a new partial `app/views/admin/dashboard/_trophy_notices.html.erb`, rendered from
  `app/views/admin/dashboard/index.html.erb` directly after the win-back section, wrapped in
  `FeatureFlag.enabled?(:trophy_beaten_notice, current_user)` so flag-off runs none of its queries. Title "Trophy
  notices"; an `admin-metric-grid` of the three values; hint "Members told another angler beat their trophy
  record, and how many logged a catch or saved a spot after the notice. Excludes test and house accounts."
- No new route, controller change or chart.
- App map: no new globs needed (`app/views/admin/**` and `app/services/admin_metrics.rb` are already in `admin`);
  update the `admin` summary to mention the trophy notice counts.
- Judge: S2F-004 (same dashboard view and `admin_spec.rb`) is on `main` but was rolled back in production (v137, fix idea I-013). Base this card on `main` as it stands after the I-013 fix lands, and render the new partial independently of the `lapsed_anglers_admin` section so either can be flagged off or reverted alone.

## Out of scope
- Email open or click tracking, push delivery counts.
- Per-member lists, drill-downs, or a series over time.
- Any change to the notice job, the cap or the column.

## Notes for the developer
- Files: `app/services/admin_metrics.rb`, `app/views/admin/dashboard/index.html.erb`,
  `app/views/admin/dashboard/_trophy_notices.html.erb` (new), `spec/services/admin_metrics_spec.rb`,
  `spec/requests/admin_spec.rb`, `docs/app_map.yml` (admin summary).
- Start after S2F-032 merges (and so S2F-031's column is on `main`). Hot files are shared with S2F-013, S2F-022 and
  S2F-004: rebase onto whichever merged first.
- Specs: set `trophy_beaten_notified_at` directly with explicit timestamps under `freeze_time`/`travel_to`; no need
  to run the job. Stub `FeatureFlag.enabled?` for the off case (unset is on in test). Count queries with
  `ActiveSupport::Notifications.subscribed` on `sql.active_record` as the other constant-query examples in
  `admin_metrics_spec.rb` do.
- Invariants: counts only (operations rule: no emails or names); `Admin::BaseController` gates auth; prosopite
  (aggregate queries only, no per-member loads).

## Log
- 2026-12-13 refiner: created (judge fix 1 on S2F-033)
- 2026-12-13 judge: approve. 5 specced criteria, counts only, at most 2 queries, population is `AnglerActivity.anglers` (origin/main) like the other win-back metrics, no migration or route, behind trophy_beaten_notice; overlaps filled.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
