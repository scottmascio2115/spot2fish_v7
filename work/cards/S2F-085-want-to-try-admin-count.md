---
id: S2F-085
title: Admins see how many spots are saved as "Want to try" on /admin
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/medium
pr: 353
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/353 (head `5ebe24f`, assignee scottmascio2115). Stacked on S2F-083 (`9607511`, PR #352): until #352 merges, the PR also shows S2F-083's commits. This card's own commits are `0619851` (failing specs) and `5ebe24f` (code). No migration.
- Quick checks (2026-12-19): `bin/verify --fast` pass, `bin/lint` pass, `bin/tests-accompany-code --base origin/main` ok, `bin/app-map --check` ok, `bin/changed-lines-coverage --only ruby --base 9607511` 6/6 lines and 2/2 arms. No JS touched, so no `yarn test` change. SPEC_CLOCK utc-midnight, month-end, year-end, leap-day: the 12 new examples pass each time.
- `CI gate` on `5ebe24f`: green (completed success).
- Red first (at `0619851`, before any code):
  - `bin/rspec spec/services/admin_metrics_spec.rb -e want_to_try_stats`: 6 examples fail with `undefined method 'want_to_try_stats' for an instance of AdminMetrics` (counts/exclusions, co-owned once, rounding, no saves zero share, no spots all zeros, one query)
  - `bin/rspec spec/requests/admin_spec.rb -e 'want to try'`: "dashboard shows the want to try panel" `expected nil.present? to be truthy`; "shows zeros with no marked spots", "shows counts only", "with its counts while want_to_try_spots is off", "counts a spot a member marks on edit" fail with `undefined method 'css'/'to_html' for nil` (no `#want-to-try` section). "refuses the dashboard, want to try included, to a member" passed already, because the gate exists before this card.
  - `spec/requests/admin_spec.rb` "dashboard shows the trip forecast panel" `expected: 6 got: 5` and "dashboard shows the smart catch form panel" `expected: 7 got: 6` (order assertions moved one place down for the new panel)
  - `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard"`: `Locator: locator('#want-to-try').getByRole('heading', { name: 'Want to try', exact: true })` element(s) not found
- bin/e2e: `e2e/journeys.spec.ts -g "admin: dashboard"` 2 passed (desktop and mobile) on `5ebe24f`. `e2e/pages.spec.ts` "admin pages are refused to a member" is unchanged.
- Files: `app/services/admin_metrics.rb` (`want_to_try_stats` + `WANT_TO_TRY_COUNTS_SQL`), `app/views/admin/dashboard/_want_to_try.html.erb` (new), `app/views/admin/dashboard/index.html.erb` (render right after `spot_patterns`), `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml` (admin summary + notes; the new partial is covered by the `app/views/admin/**` glob).
- For the reviewer:
  - The dashboard order is now bite-mode, spot-patterns, want-to-try, trip-forecast, smart-catch-form, bite-reports. The existing exact assertions moved: trip-forecast is spot-patterns + 2 and smart-catch-form is + 3, and they still use `eq`. The new test pins want-to-try = spot-patterns + 1 and trip-forecast = want-to-try + 1. `spec/requests/admin/dashboard_spec.rb` (bite-reports > spot-patterns) is unchanged and still passes.
  - `:since` is bound through `Arel.sql(sql, since: 7.days.ago)`, with no string interpolation. Soft-deleted spots are left out with `spots: { deleted_at: nil }` (Spot has no default scope).
  - Tile labels I picked (the card fixes only the title and hint): "Spots marked now", "Anglers with a marked spot", "Spots saved in the last 7 days", "Of them, marked", "Marked share of 7-day saves".
  - I added one example the card didn't list: "want_to_try_stats with no spots at all is all zeros".

## Review
Round 1 (2026-12-19), reviewed `git diff 9607511 5ebe24f` (this card's commits only: `0619851` tests, `5ebe24f` code) on PR 353.

Verdict: approve

Findings: none blocking.

Checked:
- Criterion 1: `AdminMetrics#want_to_try_stats` (app/services/admin_metrics.rb:343) is one `pick` over the four FILTERed counts in the card, on `UserSpot.unscoped.joins(:spot)` limited to `AnglerActivity.anglers` (real, non-official) with `spots.deleted_at IS NULL`; `:since` is bound through `Arel.sql(sql, since: 7.days.ago)`, no interpolation; `COUNT(DISTINCT spots.id)` counts a co-owned spot once; share is `round` of a float, 0 on no saves. Unit specs cover exclusions (smoke, official, founder), soft-deleted spots, the 7-day edge both sides, co-owned once, rounding to an Integer, zero share, all zeros and one query. Each would fail without the code (red run recorded in `## Dev`; removing DISTINCT, the angler filter or the `deleted_at` filter each breaks a spec). Request specs cover panel, hint text, zeros, flag-off and a member marking on edit; e2e journey asserts the heading.
- Order assertions: before, trip-forecast = spot-patterns + 1 and smart-catch-form = + 2; now + 2 and + 3, still `eq`, plus the new spec pins want-to-try = spot-patterns + 1 and trip-forecast = want-to-try + 1. Exactly as strong as before.
- Criterion 2: the partial renders five labelled numbers only; the counts-only spec checks no name, email, profile/spot link, spot name or coordinate and no `a/table/tr/li`; member refusal covered by request spec and the existing e2e. Gating via `Admin::BaseController` unchanged.
- Placement after `spot_patterns`, not flag-wrapped, `WantToTry` not called, no flag-registry edit. `docs/app_map.yml` admin summary and notes updated as the card says; the partial is under the `app/views/admin/**` glob.
- Scope: only the card's seven files. No migration, no route, no new outbound call.
- Test-first: `0619851` (specs only) precedes `5ebe24f` (code); `Red first:` lines present for every new test.
- CI: `CI gate` on `5ebe24fe02811250ca1706c52823ee277467cf14` completed success. Locally `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `spec/requests/admin/dashboard_spec.rb`: 158 examples, 0 failures.

Optional:
- spec/services/admin_metrics_spec.rb:1081 defines a third copy of `count_queries`; a shared helper in `spec/support` would cut the repetition (follows the file's existing pattern, so not blocking).

Review-only principles: 1 ok (no coordinates, distances or location text leave the query or view) · 2 n/a (admin-only surface) · 3 ok (no new disabled checks) · 4 n/a · 5 n/a (no form) · 6 n/a (no feed code) · 7 ok (aggregation lives in `AdminMetrics`) · 8 n/a (no backfill or migration) · 9 ok (tests fail without the change; no stub of the thing under test, the flag stub only proves the panel ignores the flag) · 10 n/a (counts only, no new way to see or act on content) · 11 ok (reuses the existing `admin-metric-grid` markup; the e2e journey runs desktop and mobile; no new system spec) · 12 ok

## QA
Round 1 (2026-12-19), worktree /home/user/wt/S2F-085, tested `5ebe24f`; pushed test-only commit `c894a52` (new head: re-score risk).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Admin sees the "Want to try" panel: marked now, anglers with one, 7-day saves, of them marked, whole-percent share (0 with no saves); test/smoke/house excluded; co-owned spot once; shown whatever the flag; zeros with nothing marked | pass | Unit `spec/services/admin_metrics_spec.rb` `#want_to_try_stats` (6 dev examples incl. one query, plus 3 QA: "counts a spot co-owned by a real angler and an excluded account once, for the real angler", "drops an unmarked spot from marked now and a spot from the window once it is 7 days old", "rounds a half share up"). Request `spec/requests/admin_spec.rb` "dashboard shows the want to try panel", "shows zeros with no marked spots", "...while want_to_try_spots is off" (flag stubbed off: counts still shown), "counts a spot a member marks on edit", plus QA "counts an old spot marked on edit as marked now only, and drops it when unmarked". e2e `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard"` 2 passed (desktop + mobile). Running app (port 3085, own dev DB): seeded QA Angler + QA Friend co-owning a marked spot (1 day old), QA Angler marked spot 20 days old, Friend unmarked spot 2 days old, smoke and house accounts each with a marked spot 1 hour old: panel went from 0/0/505/0/0% to 2/2/507/1/0%; excluded spots added nothing, co-owned counted once. Screenshots `work/screenshots/S2F-085/want-to-try-desktop.png`, `want-to-try-phone.png` (390 px, tiles stack, no horizontal overflow). |
| 2 | Member refused; panel names no angler, email, spot name or coordinate | pass | Request "want to try panel shows counts only", "refuses the dashboard, want to try included, to a member", existing "redirects a guest to sign in". e2e `bin/e2e e2e/pages.spec.ts -g "admin pages are refused to a member"` passed. Running app: QA Friend on /admin lands on / with "Admin: Access Denied" and no `#want-to-try` (`work/screenshots/S2F-085/member-refused-phone.png`); signed out lands on /users/sign_in; admin section has 0 links and only labels and numbers. |

- New QA specs proven to fail without the change (app files reverted to `9607511`): all 4 fail (`undefined method 'want_to_try_stats'` / no section).
- SPEC_CLOCK utc-midnight, month-end, year-end, leap-day: `admin_metrics_spec`, `admin_spec`, `admin/dashboard_spec` 162 examples, 0 failures each. All new and existing want-to-try examples run under `travel_to`.
- Gates on `5ebe24f`: `CI gate`, `Tests accompany code`, `RSpec` (changed-lines coverage) green; no `config/mutation.yml` subject touched. `CI gate` on `c894a52` pending at hand-off.
- Ran: `bin/verify --fast` pass; `bin/spec-for --no-system` over the card's three app files 195 examples, 0 failures (no mapped system specs). Full `bin/verify` not run (CI gate is the full run).
- Not testable on this branch: "a spot leaves it at its first catch" depends on S2F-084 (not in this stack); covered here only as "unmarking removes it from marked now".

Verdict: pass

## Conflicts
- 2026-12-19 (orchestrator record): merged main 09c5b88 (S2F-083 squash + S2F-084) -> head 5da2d53. 4 conflicts (S2F-083 add/add, app_map, journeys) resolved by 3-way merge base 9607511, no hand edits; diff vs main identical to 9607511..c894a52 apart from a hunk offset. 229/0, verify --fast, lint pass. Catch-up: not clean (conflicts, journeys offset).

## Risk
Verdict: auto_merge
- Head `5da2d53` vs main `09c5b88`. Tier medium, 17 structural points (+5 admin: `app/services/admin_metrics.rb`, `app/views/admin/dashboard/_want_to_try.html.erb`, `app/views/admin/dashboard/index.html.erb`; +12 size, 7 files, 351 lines). `bin/risk-score` exit 0.
- Changed-line coverage 100.0% (6/6), tier needs 90%. Full-suite line coverage 97.75%.
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 5430 examples, 0 failures, 63 pending (Azurite not reachable). System specs rely on `CI gate`.
- `CI gate` on `5da2d53`: completed success. RSpec (system), RSpec (non-system), Playwright e2e, Brakeman, RuboCop, Rollback safety-type checks all success.
- Gaps: none. Hard stops: none. No migration. Panel shows counts only (admin-gated, no names/coordinates), so no privacy gap found.
- History: first scoring round.

## Release
2026-12-20: merged PR 353 as e4b747331ae4f29a145943edc27c88d6294a7de9 (05:05:16Z); rollback target Heroku v239 / 1f082dbbf001480725f85eb567b0a6dedd11f38b. Release-watcher next.

## Release
- Merge sha: e4b747331ae4f29a145943edc27c88d6294a7de9. Release: Heroku v240 (previous v239, 1f082db), live 2026-12-20T05:16:05Z.
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50585047414 success.
- Watch: healthy, 16 checks, 30 minutes, ended 2026-12-20T05:50:09Z.
- Undone: nothing. Status: released
