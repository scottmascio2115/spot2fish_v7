---
id: S2F-204
title: Admins see how many catches were sent late each week
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-036             # the work/ideas.md entry this came from
branch: card/S2F-204-catches-sent-late-admin-metric
depends_on: [S2F-200]
touches_schema: false   # reads catches.sent_late, added by S2F-200
ios: false
flag: none              # admin-only counts, shown at every flag stage; this is the metric for offline_catch_queue
hard_stop: []
overlaps: [S2F-164, S2F-183, S2F-201, S2F-202, S2F-203]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
Every feature needs one number an admin can read (work/strategy.md, "Measurable"). For I-036 that is catches sent late: fish that would have been lost without the queue. The 4-week review of `offline_catch_queue` reads it next to weekly active anglers.

## Acceptance criteria
1. `/admin` shows a "Catches sent late" panel with, for the last 7 days: catches sent late, their share of all catches, and how many anglers sent one. It counts only catches marked `sent_late` and leaves out test and house accounts.
   Verify: e2e: e2e/journeys.spec.ts "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading visible) · integration: spec/requests/admin_spec.rb "dashboard shows the catches sent late panel" · unit: spec/services/admin_metrics_spec.rb "late_catch_stats counts marked catches over 7 days, excluding test and house accounts"
2. A table shows the last 12 weeks, newest first: catches sent late, all catches and weekly active anglers. A week with none shows zeros.
   Verify: integration: spec/requests/admin_spec.rb "catches sent late panel lists 12 weeks, newest first" · unit: spec/services/admin_metrics_spec.rb "late_catches_per_week fills empty weeks with zeros"
3. Bite-mode catches sent late still count in the Bite mode panel, and the queries don't grow with the number of catches.
   Verify: unit: spec/services/admin_metrics_spec.rb "a late bite-mode catch counts in both panels", "late catch figures use a fixed number of queries"
4. The panel shows counts only, with no angler, spot, species or place, and members are still refused `/admin`.
   Verify: e2e: e2e/pages.spec.ts "admin pages are refused to a member" (existing) · integration: spec/requests/admin_spec.rb "catches sent late panel shows counts only"

## Design decisions
- "Late" means `catches.sent_late`, set by the server in S2F-200 when a catch arrived on a retry or was tapped with no signal. Never work it out from `created_at` and `caught_at`: anglers log old catches by hand.
- A catch saved on its first attempt whose reply was lost is not late: it was already in the logbook.
- Weeks go by `created_at` (when it arrived), with `weekly_active_anglers`' week start and `WINBACK_WEEKS`.
- `late_catch_stats` returns `{ late:, all_catches:, late_pct:, late_anglers: }` from one aggregate query, with the population used by `bite_mode_counts`. `late_pct` is a whole percent, 0 with no catches. `late_catches_per_week` returns `{ week start Date => { late:, all_catches: } }` from two grouped queries; the view joins it with `weekly_active_anglers`.
- New partial `app/views/admin/dashboard/_late_catches.html.erb`, section id `late-catches`, with `_personal_bests.html.erb`'s markup, including the focusable scroll wrapper on the table. Render it directly after `bite_mode`, away from the line PR 437 adds. Don't check the flag.
- No new index: the range on `created_at` is the one the other panels use.

## Out of scope
- Counting catches still on phones or ones that couldn't be sent: the server never sees them.
- Charts, per-angler figures, and any edit to `docs/feature_flags.yml`.

## Notes for the developer
- Files: `app/services/admin_metrics.rb`, `app/views/admin/dashboard/index.html.erb`, the new partial, `docs/app_map.yml`, `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `e2e/journeys.spec.ts`.
- PRs 437 and 407 (S2F-164) add another panel in the same files. PRs 420 and 441 (S2F-183) edit `admin_metrics.rb`.
- Build dated records under `travel_to`. The admin journey checks that `/admin` doesn't scroll sideways on a phone.
- This can be released any time after S2F-200; it shows zeros until the flag is on.

## Log
- 2026-12-23 refiner: created
- 2026-12-23 judge: approve (overlaps filled in: S2F-201, S2F-202 and S2F-203 also edit e2e/journeys.spec.ts)
