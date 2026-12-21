---
id: S2F-153
title: Admins see the share of new catches saved with a length or weight, week by week, next to catches per angler who logged
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-028             # the work/ideas.md entry this came from
branch: card/S2F-153-personal-bests-admin-metric
depends_on: []          # counts existing catches columns only; no code from S2F-150 needed, and landing first gives the flag review a "before" baseline
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: personal_bests    # the metric for this flag; the panel itself is admin-only and not flag-gated
hard_stop: []           # no docs/feature_flags.yml edit, counts only
overlaps: []            # app/services/admin_metrics.rb, app/views/admin/dashboard/index.html.erb, spec/services/admin_metrics_spec.rb, spec/requests/admin_spec.rb: serialize with any other admin-panel card in flight (none proposed today)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
The judge (work/decisions.md, 2026-12-21, S2F-150 gate 1 round 1) required the I-028 metric to be carded in the same round as the feature: the share of new catches saved with a length or weight, before and after `personal_bests`, next to catches per active angler per week. Without it the 4-week flag review has nothing to read. Same pattern as S2F-101/S2F-062: `personal_bests` stays at admins until this card is released (S2F-150's registry entry says so in its `metric:` line).

## Acceptance criteria
Written test-first by the developer: e2e for what a person sees, a request spec for each action, a unit spec for each rule.

1. `AdminMetrics#personal_bests_stats` returns, for catches created in the last 7 days by real anglers (test and house accounts excluded as in the other panels): form catches (all but bite mode), form catches with a length or a weight, their share as a whole percent (0 when there are no form catches), and catches per angler who logged (all catches, bite mode included, over distinct loggers, one decimal, 0.0 with none), in one query.
   Verify: unit: spec/services/admin_metrics_spec.rb "personal_bests_stats counts form catches with a length or weight over 7 days, excluding test and house accounts", "personal_bests_stats with no catches reports zero share and 0.0 per angler", "personal_bests_stats uses one query"
2. `AdminMetrics#personal_bests_per_week` returns the same four numbers for each of the last `WINBACK_WEEKS` weeks (the weekly active anglers weeks, same week start), a week without catches as zeros, in a fixed number of queries whatever the number of catches.
   Verify: unit: spec/services/admin_metrics_spec.rb "personal_bests_per_week gives each of the last 12 weeks its share and catches per angler", "personal_bests_per_week shows a week with no catches as zeros", "personal_bests_per_week runs at most four queries"
3. An admin's `/admin` dashboard shows a "Personal bests" panel with the 7-day tiles and a weekly table (week of, form catches, with a size, share, catches per angler who logged), newest week first. It is shown whatever the `personal_bests` stage and shows zeros when there are no catches.
   Verify: e2e: e2e/journeys.spec.ts "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading "Personal bests" visible) · integration: spec/requests/admin_spec.rb "dashboard shows the personal bests panel with 7-day tiles and the weekly table", "personal bests panel shows zeros with no catches"
4. A member opening `/admin` is still refused, and the panel names no angler, email, spot, species, bait or coordinate (counts only).
   Verify: e2e: e2e/pages.spec.ts "admin pages are refused to a member" (existing) · integration: spec/requests/admin_spec.rb "personal bests panel shows counts only"

## Design decisions
- No migration and no new column: "with a size" is `catches.length IS NOT NULL OR catches.weight IS NOT NULL`; "form catch" is `catches.logged_via IS DISTINCT FROM 'bite_mode'` (bite mode has no size fields, so counting its taps would dilute the share whether or not anglers log sizes).
- Population and window: the `bite_mode_counts` ones, `Catch.unscoped.where(user_id: AnglerActivity.anglers.select(:id), created_at: 7.days.ago..)`. Add `PERSONAL_BESTS_COUNTS_SQL` next to `SMART_CATCH_FORM_COUNTS_SQL`: `COUNT(*)`, `COUNT(*) FILTER (WHERE <form>)`, `COUNT(*) FILTER (WHERE <form> AND (catches.length IS NOT NULL OR catches.weight IS NOT NULL))`, `COUNT(DISTINCT catches.user_id)`, read with one `pick`. `personal_bests_stats` returns `{ form_catches:, with_size:, with_size_pct:, catches_per_active_angler: }`; `with_size_pct = form_catches.zero? ? 0 : (with_size * 100.0 / form_catches).round`; per angler as in `bite_mode_stats`. Do not use `percentage_of`.
- Weekly: `personal_bests_per_week(weeks: WINBACK_WEEKS)` returns `{ week start Date => { form_catches:, with_size:, with_size_pct:, catches_per_active_angler: } }` for the same population over the last `weeks` weeks, built from groupdate `group_by_week(:created_at, last: weeks, week_start: Date.beginning_of_week)` counts (at most four grouped queries: all, form, form with size, distinct loggers). Same week boundaries as `weekly_active_anglers`.
- "Before and after the flag": the weekly table is the before/after view. The flag's stage changes are dated by `bin/flag` and the release log; the panel does not read `FeatureFlag` or production config. Landing this card before S2F-150 is fine and gives weeks of "before".
- Panel `app/views/admin/dashboard/_personal_bests.html.erb`: same markup as `_bite_reports.html.erb` (`admin-section`, id `personal-bests`, title "Personal bests", hint "New catches in the last 7 days (bite mode left out of the share) and how many were saved with a length or weight. Excludes test and house accounts."). Tiles: "Form catches", "With a length or weight", "Share with a size", "Catches per angler who logged". Weekly table in `m3-table` (as `_blog_views.html.erb`) under an `admin-chart__title` "By week", hint "Last 12 weeks: compare the weeks before and after personal_bests changed stage." Rendered from `admin/dashboard/index.html.erb` right after the `smart_catch_form` render. Not flag-gated. No new SCSS.
- Do NOT edit `docs/feature_flags.yml`: S2F-150's new `personal_bests` entry already names this panel in its `metric:` line. If its wording ends up not matching, leave it and say so in ## Dev.
- `docs/app_map.yml`: add the partial to the `admin` feature and one sentence to its notes ("Personal bests panel: share of form catches with a length or weight, 7 days and by week, S2F-153").

## Out of scope
- Counting personal bests themselves, notices shown, or chip views (not the judged metric; would need event logging).
- Any member-visible change, the flag stage, or `docs/feature_flags.yml`.
- Charts beyond the table; per-angler or per-species breakdowns.

## Notes for the developer
- Files: `app/services/admin_metrics.rb`, `app/views/admin/dashboard/{index,_personal_bests}.html.erb`, `docs/app_map.yml`; specs `spec/services/admin_metrics_spec.rb` (model on the `#smart_catch_form_stats` and `#bite_reports_per_week` blocks), `spec/requests/admin_spec.rb`, `e2e/journeys.spec.ts` (one heading assertion in the existing admin journey).
- Invariants: counts only on /admin (operations rule: no names, emails, coordinates, species, baits). N+1: aggregate queries only, never per catch or per week. `Admin::BaseController` gate unchanged; `ensure_eula!` unchanged.
- Time: build every dated record in the specs under `travel_to` (SPEC_CLOCK runs month-end, year-end and leap-day); the 7-day edge is `created_at >= 7.days.ago`.
- Placement in `index.html.erb` sits next to S2F-101's panel; if another admin-panel card lands first, rebase onto it.

## Log
- 2026-12-21 refiner: created (round 2 of I-028; the metric card the judge required with S2F-150)
- 2026-12-21 judge: approve (gate 1 round 1): 4 observable criteria with real Verify paths (spec/services/admin_metrics_spec.rb, spec/requests/admin_spec.rb, e2e/journeys.spec.ts:1173 admin journey, e2e/pages.spec.ts:249 existing refusal test); counts only, aggregate queries, same population as bite_mode_counts and same week boundaries as weekly_active_anglers; no migration, no docs/feature_flags.yml edit; may land before S2F-150 (gives a before baseline). hard_stop [].

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
