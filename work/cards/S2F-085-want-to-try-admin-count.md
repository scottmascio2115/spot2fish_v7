---
id: S2F-085
title: Admins see how many spots are saved as "Want to try" on /admin
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-051
branch: card/S2F-085-want-to-try-admin-count
depends_on: [S2F-083]   # the spots.want_to_try column
touches_schema: false
ios: false
flag: want_to_try_spots   # the panel itself is not flag-gated (admin only; zeros while the flag is off), as with the bite mode and What works here panels
hard_stop: []
overlaps: [S2F-083, S2F-084]   # same feature; app/services/admin_metrics.rb and app/views/admin/dashboard/index.html.erb are also where I-053's bite-reports-per-week card (reserved S2F-089..S2F-092) adds its count
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
I-051 asks for a "spots saved as want-to-try" count on /admin. A want-to-try spot is a saved
spot, so it counts toward the 10,000-spot north star, and the split between proven and scouting
spots is worth seeing separately. S2F-083's registry entry names this panel as the
`want_to_try_spots` metric, required before the flag goes past admins.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. An admin's `/admin` dashboard shows a "Want to try" panel with: spots marked want to try now, anglers with at least one marked spot, spots saved in the last 7 days, how many of those are marked want to try, and that share as a whole percent (0 when no spots were saved). Test, smoke and house (official) accounts are excluded as in the other panels; a spot co-owned by two anglers counts once. It is shown whatever the flag stage and shows zeros while nobody has marked a spot.
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading "Want to try" visible) · integration: `spec/requests/admin_spec.rb` "dashboard shows the want to try panel" and "want to try panel shows zeros with no marked spots" · unit: `spec/services/admin_metrics_spec.rb` "want_to_try_stats counts marked spots, their anglers and the 7-day share, excluding test and house accounts", "want_to_try_stats counts a co-owned spot once", "want_to_try_stats with no saves reports zero share" and "want_to_try_stats uses one query"
2. A member opening `/admin` is still refused, and the panel names no angler, email, spot name or coordinate (counts only).
   Verify: e2e: `e2e/pages.spec.ts` "admin pages are refused to a member" (existing) · integration: `spec/requests/admin_spec.rb` "want to try panel shows counts only" (no seeded angler name, email or spot name in the section)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- `AdminMetrics#want_to_try_stats` returns `{ marked_spots:, marked_anglers:, saved_7d:, marked_7d:, marked_pct_7d: }` from ONE aggregate query: `UserSpot.unscoped.joins(:spot).where(user_id: AnglerActivity.anglers.select(:id))` with `pick` over `COUNT(DISTINCT spots.id) FILTER (WHERE spots.want_to_try)`, `COUNT(DISTINCT user_spots.user_id) FILTER (WHERE spots.want_to_try)`, `COUNT(DISTINCT spots.id) FILTER (WHERE spots.created_at >= :since)` and `COUNT(DISTINCT spots.id) FILTER (WHERE spots.want_to_try AND spots.created_at >= :since)`, `since = 7.days.ago` (bind it, no string interpolation). Soft-deleted spots (`deleted_at` present) are excluded. `marked_pct_7d` = `(marked_7d * 100.0 / saved_7d).round`, 0 when `saved_7d` is zero. Follow the `bite_mode_stats` / `spot_patterns_stats` shape and comment style.
- "Marked now" is the current state: a spot cleared by its first catch (S2F-084) no longer counts. The 7-day figures use `spots.created_at`, so a spot marked later on edit counts in "marked now" but its 7-day bucket depends on when it was saved; the hint line says so.
- View: new `app/views/admin/dashboard/_want_to_try.html.erb`, a copy of `_bite_mode.html.erb`'s markup (`admin-section`, `id="want-to-try"`, title "Want to try", hint "Spots anglers saved as places they haven't fished yet. Marked now is today's count; a spot leaves it at its first catch. The 7-day figures are spots saved in the last 7 days. Excludes test and house accounts."), rendered in `admin/dashboard/index.html.erb` right after `render 'spot_patterns'`. Not wrapped in a flag check. `WantToTry` is not called here.
- No flag registry edit (the metric line in S2F-083's entry already names this panel).
- Judge (open question 1): no. Ship counts from the boolean only. A `spots.want_to_try_cleared_at` column would be a second migration for I-051 before the first has shown any use. Revisit at `want_to_try_spots`'s 4-week review, as its own card, if Scott wants the conversion.
- `docs/app_map.yml` `admin`: summary gains "a Want to try section (spots marked now, anglers with one, 7-day saves and share; counts only, not flag-gated)"; notes gain the method and its one-query shape.

## Out of scope
- Counting first catches at listed spots (would need a timestamp column; see open question 1).
- A chart or trend series, per-angler lists, any export.
- Changing the north-star spot count or the activation funnel.

## Open questions
1. Should the 4-week flag review also see "listed spots that got their first catch" (the conversion the idea calls "a small moment worth having")? It needs a new nullable `spots.want_to_try_cleared_at` set by S2F-084's `clear_for_catch!`, i.e. a second additive migration in its own card. Refiner's default if unanswered: no; this card ships counts from the boolean only, and the conversion is left for after the 4-week review.

## Notes for the developer
- Files: `app/services/admin_metrics.rb`, `app/views/admin/dashboard/_want_to_try.html.erb` (new), `app/views/admin/dashboard/index.html.erb`, `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml`.
- Invariants: counts only (operations rule: no names, emails, spot names or coordinates); `Admin::BaseController` gating unchanged; N+1: one query, assert it with the query-count helper used by the `bite_mode_stats` spec. Spot privacy: nothing location-bearing leaves the query.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1); open question 1 answered: no (Judge line in Design decisions)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
