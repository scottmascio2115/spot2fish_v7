---
id: S2F-164
title: Admins see how many signups came from shared catch links
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-164-shared-catch-signups-admin-count
depends_on: [S2F-163]
touches_schema: false
ios: false
flag: none                # admin-only counts, shown at every stage of catch_share_link, like the other panels
hard_stop: []
overlaps: [S2F-153]   # PR 385 edits admin_metrics.rb, dashboard/index.html.erb, admin_spec.rb, admin_metrics_spec.rb and the admin journey; it merges first
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
Strategy theme 5 says growth work must be measured, and a signup that never logs anything is not
a win. This is `catch_share_link`'s metric, needed before the flag goes past admins.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. `/admin` shows a "Shared catch signups" panel with: signups from shared catch links in the last 7 days, all signups in the last 7 days, signups from shared catch links in total, and how many of that total have logged a catch, saved a spot or posted a bite report. With no such signups the shared-link figures are zeros.
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading visible) · integration: `spec/requests/admin_spec.rb` "dashboard shows the shared catch signups panel", "shared catch signups shows zeros" · unit: `spec/services/admin_metrics_spec.rb` "catch_share_signup_stats counts the week, the total and the active ones"
2. Smoke-test and official accounts are left out of every figure.
   Verify: unit: `spec/services/admin_metrics_spec.rb` "catch_share_signup_stats leaves out smoke and official accounts"
3. The panel shows counts only (no name, email, catch or link), and members are still refused `/admin`.
   Verify: e2e: `e2e/pages.spec.ts` "admin pages are refused to a member" (existing) · integration: `spec/requests/admin_spec.rb` "shared catch signups shows counts only"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- `AdminMetrics#catch_share_signup_stats` returns `{ week:, all_week:, total:, active: }` over `AnglerActivity.anglers`, by `created_at` and `signup_source`. "Active" is membership in `AnglerActivity.events`. At most two aggregate queries, with values bound.
- New partial `app/views/admin/dashboard/_catch_share_signups.html.erb`, using the markup of `_bite_mode.html.erb`, `id="catch-share-signups"`, rendered right before `blog_views`. No flag check.
- The hint says that counts start when S2F-163 shipped, that they include accounts not yet confirmed, and that someone who opens the link in one browser and signs up in another (or in the iOS app) is not counted.
- No chart, weekly table or other sources. I-075 will show all sources and may replace this panel.
- Judge: the panel hint also says that visitors whose browser sends Do Not Track or Global Privacy Control are not counted (S2F-163, round-1 fix 1).

## Out of scope
- Counting shares, link opens or previews (each needs its own storage and a privacy decision).
- Naming the angler or catch that brought a signup.

## Notes for the developer
- Files: `app/services/admin_metrics.rb`, the new partial, `app/views/admin/dashboard/index.html.erb`, the specs above, `docs/app_map.yml` (`admin`).
- PR 385 adds a panel to the same list: rebase on it, and move any exact panel-order assertions instead of loosening them.
- Invariants: aggregation only in `AdminMetrics`; counts only; no N+1.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: approve (gate 1 round 1): 3 observable criteria with Verify paths, counts only, the smallest metric strategy asks for; judge added one hint line

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
