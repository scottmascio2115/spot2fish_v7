---
id: S2F-004
title: /admin shows weekly active anglers, lapsed anglers (30/60/90+ days) and how many came back
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-006             # the work/ideas.md entry this came from
branch: card/S2F-004-admin-lapsed-anglers-section
depends_on: [S2F-002]   # needs AdminMetrics#weekly_active_anglers, #lapsed_anglers, #returned_anglers, #winback_series
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: lapsed_anglers_admin # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-013, S2F-022] # both edit app/views/admin/analytics/engagement.html.erb; S2F-013 also the admin dashboard view; all add to spec/requests/admin_spec.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [admin, frontend, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
S2F-002 computes weekly active, lapsed and returning anglers (active = logged a catch or saved a spot), but
nothing shows them. Scott needs to see them on /admin to know who has gone quiet and whether the win-back work
(I-007, I-008) brings anglers back. The existing /admin/engagement "Active anglers" snapshot is based on
sign-ins, which conflicts with the strategy's definition of active. Idea I-006 (split from S2F-002 by the judge).

## Acceptance criteria

1. With `FEATURE_LAPSED_ANGLERS_ADMIN=admins` and real anglers with catches and saved spots, when an admin opens
   /admin, the dashboard shows an "Active & lapsed anglers" section with the weekly chart (series "Active" and
   "Came back"), the four bucket counts (Active (<30 days), Quiet 30–59 days, Quiet 60–89 days, Quiet 90+ days)
   with the values `AdminMetrics` returns, and "Came back this week".
   Verify: spec/requests/admin_spec.rb "the win-back section on the dashboard shows active, lapsed and came-back counts"
2. The section shows counts only: no angler names, emails, profile links or per-angler rows, even with
   anglers in every bucket. A signed-in non-admin requesting /admin is still redirected.
   Verify: spec/requests/admin_spec.rb "the win-back section shows no per-angler details and stays admin-only"
3. With the flag off (`FEATURE_LAPSED_ANGLERS_ADMIN` unset), /admin renders without the section and none of the
   win-back `AdminMetrics` methods is called.
   Verify: spec/requests/admin_spec.rb "the win-back section is hidden when lapsed_anglers_admin is off" (expects `weekly_active_anglers`, `lapsed_anglers`, `returned_anglers`, `winback_series` not received)
4. The /admin/engagement "Active anglers" snapshot is relabelled "Recent sign-ins" (same numbers), so the only
   thing called "active" in admin is the catch-or-spot definition. This relabel is not behind the flag.
   Verify: spec/requests/admin_spec.rb "the engagement page labels the sign-in snapshot as recent sign-ins"

## Design decisions

- Placement: a new `<section class="admin-section">` on `app/views/admin/dashboard/index.html.erb` directly
  after the KPI grid section (before the "New Anglers"/"AI Prompts" charts), titled "Active & lapsed anglers"
  (`admin-section__title`), wrapped in `FeatureFlag.enabled?(:lapsed_anglers_admin, current_user)`.
- Content: a Chartkick `line_chart` of `@metrics.winback_series` and an `admin-metric-grid` with five tiles: the
  four `lapsed_anglers` buckets (labels exactly as the hash keys) plus "Came back this week" (the current week's
  value from `returned_anglers`). Hint text under the title: "Active = logged a catch or saved a spot. Excludes
  test and house accounts."
- Call the metrics from the view inside the flag check (or via a helper/partial
  `admin/dashboard/_winback.html.erb` rendered inside it); do not compute them in the controller unconditionally,
  so flag-off runs none of the queries. Compute `returned_anglers` once and reuse it for the chart and the tile
  (e.g. call `winback_series` and read the "Came back" series' last value) so the section does not repeat queries.
- Engagement relabel: change only the heading text "Active anglers" to "Recent sign-ins" in
  `app/views/admin/analytics/engagement.html.erb`; the `active_users_snapshot` method name and numbers stay.
- Flag: the page is admin-only, so `admins` and `on` behave the same. Unset in production means hidden until
  Scott sets `FEATURE_LAPSED_ANGLERS_ADMIN=admins` (or `on`).
- Chartkick helpers only (already loaded by `admin.js` in the admin layout); no new JS, no new SCSS beyond
  existing `admin-*` classes.
- Judge: in test an unset flag counts as on (`lib/feature_flag.rb`), so criterion 3's spec represents production's unset value by setting `FEATURE_LAPSED_ANGLERS_ADMIN=off` (or stubbing `FeatureFlag.enabled?(:lapsed_anglers_admin, ...)` false). The relabel in criterion 4 is admin-only text, so it needs no flag.

## Out of scope
- Any change to the metric definitions or queries (S2F-002).
- Any per-angler list, export or drill-down of who is lapsed.
- Showing these metrics on /admin/engagement or any page besides /admin.
- Win-back email (I-007) and welcome-back card (I-008) metrics (S2F-013, S2F-022).

## Notes for the developer
- Files: `app/views/admin/dashboard/index.html.erb` (plus optional new `_winback` partial),
  `app/views/admin/analytics/engagement.html.erb`, `spec/requests/admin_spec.rb`. Add any new partial to the
  `admin` feature in `docs/app_map.yml` and note the dashboard section in its summary.
- Invariants: counts only (operations rule: signals carry counts, never names/emails/coordinates);
  `Admin::BaseController` already gates admin auth and `ensure_eula!`; N+1 (prosopite raises in request specs;
  the metrics are aggregate SQL from S2F-002).
- Toggle the flag in specs via the env var the way existing `FeatureFlag` specs do (`lib/feature_flag.rb`);
  use `travel_to` and explicit `created_at` so bucket values are deterministic.
- Overlaps: S2F-013 and S2F-022 also edit the engagement view and `admin_spec.rb`; rebase onto whichever merges
  first. S2F-022's note expects the relabel here.

## Log
- 2026-12-12 refiner: created by splitting S2F-002 per judge fix 1 (old criteria 5-7, plus the counts-only/admin-only check split out of old criterion 5).
- 2026-12-12 judge: approve (round 2, new card from the S2F-002 split). 4 criteria with specs, flag lapsed_anglers_admin, counts only; Judge note added on testing the flag-off case.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/262 (head 274d21e)
- bin/verify: 2026-12-13, everything green except the system specs. All 281 rspec failures are `spec/system/**` because Chrome cannot start in this sandbox (ChromeDriver mismatch; the driver download is blocked). There were 0 non-system failures out of 4374 examples. The other steps were run by hand and all pass: bin/rubocop (no offenses), bin/lint, brakeman (0 warnings), yarn test (292 passed), bin/app-map --check, bin/tests-accompany-code and spec/routing (926 examples). bin/changed-lines-coverage could not run locally because it needs the JS coverage file; CI runs it. System specs are left to CI.
- Files: `app/views/admin/dashboard/_winback.html.erb` (new), `app/views/admin/dashboard/index.html.erb`, `app/views/admin/analytics/engagement.html.erb`, `spec/requests/admin_spec.rb`, `docs/app_map.yml` (admin summary and notes).
- Criteria: 1 to 4 are each covered by the request spec named in their Verify line, all in `spec/requests/admin_spec.rb`.
- For the reviewer:
  - "Came back this week" is the last value of the "Came back" series from `winback_series`. That way `returned_anglers` is computed once, not twice.
  - The flag-off spec swaps `AdminMetrics.new` for a spied real instance and asserts that none of the 4 win-back methods is called. With the guard replaced by `if true`, that spec fails.
  - The engagement spec reads the snapshot after the request, because the admin's own visit updates `last_sign_in_at`.
  - No new routes, JS or SCSS.
