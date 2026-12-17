---
id: S2F-092
title: A bite report makes an angler active, and admins see bite reports per week
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-053
branch: card/S2F-092-bite-reports-count-as-active
depends_on: [S2F-089]   # the spot_reports table and model
touches_schema: false
ios: false
flag: spot_bite_reports # the feature's metric; the admin section and the activity definition are not flag-gated (no rows exist until members can post)
hard_stop: []
overlaps: [S2F-082, S2F-085]            # judge: both edit admin_metrics.rb and admin/dashboard/index.html.erb; app/services/admin_metrics.rb, app/services/angler_activity.rb, app/views/admin/dashboard/index.html.erb: no other proposed card touches them at refine time
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
Scott decided on 2026-12-17 (22:23Z; work/strategy.md "Active angler" and the weekly goal) that
posting a bite report on a spot counts as activity, like logging a catch or saving a spot,
effective once I-053 ships. `AnglerActivity` is the one definition the admin numbers, the
welcome-back card and the win-back email agree on, so it must include `spot_reports`. Strategy
"Guardrails, Measurable" also needs the feature's own number on /admin: bite reports per week.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. `AnglerActivity.events` includes one row per bite report (its `created_at`) for real, non-official anglers, alongside catches and spot saves, and `AnglerActivity.last_active_at(user)` takes the latest of the three.
   Verify: unit: `spec/services/angler_activity_spec.rb` "counts a bite report as an event at its created_at", "leaves out smoke-test and official anglers' bite reports", "last_active_at is the latest catch, save or bite report"
2. On /admin, an angler whose only activity in a week is a bite report counts in that week's "Active" number and in the "active (<30 days)" lapsed bucket, and the section's hint says "logged a catch, saved a spot or posted a bite report".
   Verify: unit: `spec/services/admin_metrics_spec.rb` "weekly_active_anglers counts a bite-report-only angler", "lapsed_anglers puts a recent bite reporter in the active bucket" · integration: `spec/requests/admin/dashboard_spec.rb` "the active anglers hint names bite reports"
3. The welcome-back card is not shown to an angler whose last 30 days hold only a bite report, and the win-back recap ("Your spots are waiting") is not sent to one who posted a bite report in the last 30 days; an angler whose only activity ever is a bite report is not added to its audience.
   Verify: unit: `spec/services/welcome_back_spec.rb` "a recent bite report means not lapsed"; `spec/services/winback_audience_spec.rb` "a bite report in the last 30 days keeps an angler out", "a bite report alone does not put an angler in the audience"
4. The /admin dashboard has a "Bite reports" section showing, for the last 7 days, bite reports posted, anglers who posted one, reports with an ice thickness, and reports currently under review, plus a weekly bite-reports chart over the same weeks as the active-anglers chart; counts only (no names, notes, spots or links), real non-official anglers only, shown whatever the flag stage (zeros while it is off).
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (assert the "Bite reports" heading) · integration: `spec/requests/admin/dashboard_spec.rb` "shows the Bite reports counts", "a member is refused /admin" (existing) · unit: `spec/services/admin_metrics_spec.rb` "bite_report_stats counts the last 7 days, anglers, ice and under review", "bite_reports_per_week returns every week, zero-filled"
5. Each of these is a fixed number of aggregate queries whatever the number of anglers and reports.
   Verify: unit: `spec/services/admin_metrics_spec.rb` "bite_report_stats is one query", "bite_reports_per_week is one query" · integration: `spec/requests/admin/dashboard_spec.rb` dashboard query count unchanged between 1 and 20 bite reports

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- `AnglerActivity.events`: the union gains `SpotReport` as a third arm (`[Catch, UserSpot, SpotReport]`), same `select(:user_id, :created_at)` and `user_id: anglers.select(:id)`; `last_active_at` takes `GREATEST` over the three maxima. Keep the alias trick (`UserSpot` table alias) unchanged. Update the class comment ("a catch, a saved spot or a bite report").
- `WinbackAudience.lapsed`: add only `where.not(activity(SpotReport, since: now - QUIET).exists)` (a recent bite report means not quiet); the "did something once" OR stays catches and saves, because the recap is about the angler's own spots and catches and would be empty for someone with only a bite report. Update its comment to say so. The audience can only shrink; `WinbackMailer` copy, caps and timing are unchanged.
- Judge: the narrower win-back reading is confirmed: a recent bite report only removes an angler from the audience; a bite-report-only angler is never added. Widening the audience would be a new email send (email budget, Scott), and the recap would have nothing of theirs to show.
- `WelcomeBack` reads `AnglerActivity.last_active_at`, so it changes with no code edit; update its comment and the `feed` notes in `docs/app_map.yml` ("without a catch, saved spot or bite report").
- `AdminMetrics#bite_report_stats` returns `{ reports:, anglers:, with_ice:, under_review: }` from one `SpotReport.unscoped.where(user_id: AnglerActivity.anglers.select(:id), created_at: 7.days.ago..).pick(...)` with `COUNT(*)`, `COUNT(DISTINCT user_id)`, `COUNT(*) FILTER (WHERE ice_thickness_in IS NOT NULL)` and `COUNT(*) FILTER (WHERE EXISTS pending report)`. `AdminMetrics#bite_reports_per_week(weeks: WINBACK_WEEKS)` uses `group_by_week(:created_at, last: weeks, week_start: Date.beginning_of_week).count`, same population.
- View `app/views/admin/dashboard/_bite_reports.html.erb`, rendered after `_spot_patterns` in `admin/dashboard/index.html.erb`, same `admin-section` / `admin-metric-grid` markup as `_bite_mode`, plus a Chartkick `column_chart` of `bite_reports_per_week`. Hint: "Bite reports posted on spots in the last 7 days. Excludes test and house accounts." Not flag-gated (as `_bite_mode`/`_spot_patterns`).
- The `_winback` section hint (and any admin copy that defines active as "a catch or a saved spot") changes to "logged a catch, saved a spot or posted a bite report". No member-facing copy changes.
- `docs/app_map.yml`: `admin` summary and notes name the Bite reports section and the new activity definition; new partial in its code via the existing `app/views/admin/**` glob.

## Out of scope
- Any change to how catches or saves count, to `RankingSeed`/`AnglerRanker`, or to win-back email timing or copy.
- A `docs/feature_flags.yml` edit (S2F-090 already names this section as the metric).
- Slice 2 metrics (feed item, bite mode prompt): DEFERRED with Slice 2.

## Notes for the developer
- Files: `app/services/angler_activity.rb`, `app/services/winback_audience.rb`, `app/services/welcome_back.rb` (comment only), `app/services/admin_metrics.rb`, `app/views/admin/dashboard/_bite_reports.html.erb`, `app/views/admin/dashboard/index.html.erb`, `app/views/admin/dashboard/_winback.html.erb` (hint copy), `docs/app_map.yml`, the specs named above, `e2e/journeys.spec.ts`.
- Invariants: counts only, never names/coordinates/notes on /admin (`docs/operations.md` signal rule); N+1 / fixed aggregate queries; `Admin::BaseController` gate unchanged.
- Can ship before S2F-090/S2F-091 (it reads only the table): with no rows, every number is unchanged and the section shows zeros.
- Email: the win-back audience can only shrink, so no email budget question; `winback_email` flag untouched.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1); narrower win-back reading confirmed; judge filled overlaps (S2F-082, S2F-085)
