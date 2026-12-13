---
id: S2F-004
title: /admin shows weekly active anglers, lapsed anglers (30/60/90+ days) and how many came back
status: released           # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-016             # the work/ideas.md entry this came from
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 2, refine: 0 }
risk: auto_merge/low
pr: 262
---

## Why
S2F-002 computes weekly active, lapsed and returning anglers (active = logged a catch or saved a spot), but
nothing shows them. Scott needs to see them on /admin to know who has gone quiet and whether the win-back work
(I-007, I-008) brings anglers back. The existing /admin/engagement "Active anglers" snapshot is based on
sign-ins, which conflicts with the strategy's definition of active. Idea I-016 (split from S2F-002 by the judge).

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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk
History: round 1 auto_merge/low at 11f1a70; round 2 (this one) at e1d6690.

Verdict: auto_merge
Scored head: e1d66909a588398b2bd8eff49be216aa66faca4f. Tier: low, 11 structural points (+5 admin views, +6 size), 8 files, 208 lines. Exit code 0.
- Changed-line coverage: 100% (0/0 executable Ruby lines; the diff is ERB, specs, e2e and docs), tier needs 80%. Request specs cover all 4 criteria, including the new margin assertion.
- Specs: full `bin/rspec`: 4432 examples, 282 failures. 281 are `spec/system/**` (Chrome cannot start here; CI runs them). The 282nd, `spec/requests/reports_limit_spec.rb:106` (rack-attack report throttle), is not touched by this diff and passes in isolation (10 examples, 0 failures); treated as an order-dependent flake. Dev and QA saw 0 non-system failures on this code.
- `CI gate` on e1d6690: completed / success, no failed checks.
- Hard stops: none. No migration, no iOS, no secrets, no spot coordinates; counts only, behind `lapsed_anglers_admin`.
- Sanity check: the one change since 11f1a70 is an inline margin-top on the chart card in `_winback.html.erb`. No raise.
Gaps: none.

## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/262 (head 89f23c7). `CI gate` on 89f23c7: success, including `Playwright e2e`.
- bin/verify: 2026-12-13. Green except the system specs. All 281 rspec failures are `spec/system/**`: Chrome cannot start in this sandbox because the driver download is blocked. There were 0 non-system failures out of 4374 examples. bin/verify stops after rspec, so the remaining steps were run by hand: bin/rubocop, bin/lint, brakeman and yarn test all exit 0, and bin/app-map --check and bin/test-hygiene are clean. CI ran the system specs, which pass.
- Files: `app/views/admin/dashboard/_winback.html.erb` (new), `app/views/admin/dashboard/index.html.erb`, `app/views/admin/analytics/engagement.html.erb`, `spec/requests/admin_spec.rb`, `docs/app_map.yml` (admin summary and notes). The CI fix also touched `e2e/support/journey.ts`, `e2e/journeys.spec.ts` and `docs/test_reliability.md`.
- Criteria: 1 to 4 are each covered by the request spec named in their Verify line, all in `spec/requests/admin_spec.rb`.
- CI failure on the first head (274d21e): `Playwright e2e` was red in the spots journey (journeys-desktop), which this card does not touch. The visibility select still held `private_spot` after the click on "Public". The cause is that the click on the option was lost while the md-select's menu was still animating open: when the menu opens upwards, its items slide into place during the animation. Reproduced locally with the select at the bottom of the viewport and 4x CPU throttling: a click straight after opening selected nothing 20 of 20 times, and after waiting for the select's `opened` event, 20 of 20 selected. The fix is a new helper, `chooseOption` (`e2e/support/journey.ts`), which waits for `opened` before clicking; the spots and trips journeys now use it. Locally, both journeys passed 16 of 16 (desktop and mobile, 4 repeats each). The case is recorded in the known-flaky table in `docs/test_reliability.md`. This was fixed in the test, not by a re-run, and no test was weakened.
- For the reviewer:
  - "Came back this week" is the last value of the "Came back" series from `winback_series`. That way `returned_anglers` is computed once, not twice.
  - The flag-off spec swaps `AdminMetrics.new` for a spied real instance and asserts that none of the 4 win-back methods is called. With the guard replaced by `if true`, that spec fails.
  - The engagement spec reads the snapshot after the request, because the admin's own visit updates `last_sign_in_at`.
  - No new routes, JS or SCSS.
  - The PR body ends with the required attribution lines. After them, something outside the repo appends a "_Generated by Claude Code_" footer on every update, so it could not be removed.
- Visual round 1 fix (2026-12-13), head e1d66909: `CI gate` on e1d66909 completed / success.
  - Finding (breakage, no gap above the "Weekly active anglers" chart): fixed. `app/views/admin/dashboard/_winback.html.erb` gives the chart `style="margin-top: 1.25rem;"`, the same gutter as growth.html.erb:31 and funnel.html.erb:33. No new SCSS. Browser check on PORT 3014 (Playwright, seeded qa-admin): the gap between the tile grid and the chart card is now 20 px at both 1280 and 412 wide, with no horizontal scroll. Screenshots: `/tmp/s2f004vis/winback-{desktop,mobile}.png`.
  - Test: the dashboard spec "the win-back section on the dashboard shows active, lapsed and came-back counts" now also asserts that `.admin-metric-grid + .admin-chart` carries the margin-top. It fails without the fix and passes with it. All 40 examples in `spec/requests/admin_spec.rb` pass.
  - bin/verify 2026-12-13: 4432 examples, 281 failures, all of them `spec/system/**` (Chrome cannot start here, same as before), 0 non-system failures. Run by hand: rubocop, lint, brakeman, yarn test and app-map --check all exit 0.

## Review
History: round 1 approve at 89f23c7 (0 findings, 4 optional nits). Round 2 approve at 11f1a70 (0 findings; clean merge of main, QA's e4691fd spec strengthens criterion 1). Round 3 approve at e1d6690 (0 findings; Visual gutter fix). Round 4 is below.

Verdict: approve

Round 4 at head 2ed95c1 (PR 262), after the catch-up merge of main 9533772 (S2F-020) into e1d6690. The merge conflicted (`## Conflicts` Round 2), so this is not a clean catch-up and the hunk was reviewed in full.

Diff identity: old `af72274..e1d6690` (merge-base af722745) vs new `9533772..2ed95c1` (merge-base 95337723). Every +/- line is identical (`diff` over `^[-+]` lines of both ranges: no output). The only other difference is context in the `docs/app_map.yml` admin `notes` hunk. In the new range the trailing context is main's `AnglerActivity.last_active_at(user)` sentence. In the old range it was the start of the `email_broadcasts` entry. It is not byte-identical apart from `index` lines, so per `docs/agent_workflow.md` step 7 this is not a clean catch-up. The card's own changes are unchanged since e1d6690.

Findings: none blocking.

- Conflict resolution, `docs/app_map.yml:519-531` (admin `notes`): correct. The branch's text replaces "Nothing renders them yet." That sentence became false once `_winback` renders the metrics. Main's three-line `last_active_at` sentence is kept word for word after it. Nothing of main's is lost: main's other app_map additions (WelcomeBack under the feed feature) are untouched by this diff.
- Semantic overlap: main adds `AnglerActivity.last_active_at` (single-user, additive) and `WelcomeBack`, and leaves `AdminMetrics`, `lib/feature_flag.rb` and the relations behind the win-back aggregates as they were. The card's views and specs read only those aggregates, so main's changes cannot affect the card's behaviour.
- Rest of the diff (8 files, +199/-9): re-read in full at 2ed95c1. It is the same as approved in rounds 1-3. Criteria 1-4 each have their named request spec in `spec/requests/admin_spec.rb`. The flag guard is in the view, so flag-off runs no win-back query (spied real instance). The section is counts only (no `a/table/tr/li`, no names or emails). Admin gating is unchanged (`Admin::BaseController`). No route, JS, SCSS or migration is added. Nothing was deleted, skipped or loosened.
- CI: `CI gate` check run on 2ed95c1db960736b0a133b666febbc988a278d5e is completed / success (queried via the GitHub check-runs API). No `.github/`, `script/ci/` or `bin/ci-*` file is in the diff.

Optional (carried over, still open): the `select.evaluate` promise created before `select.click()` in `e2e/support/journey.ts:102` is fine in practice, but a comment saying the listener must be attached first would help; the "about one time in six" comment at `e2e/support/journey.ts:99` disagrees with the "20 of 20" in `docs/test_reliability.md`; the PR body attribution footer.

Review-only principles: 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 ok (views call existing `AdminMetrics` methods only) · 8 n/a · 9 ok (each criterion spec fails without its change; the flag-off spec spies a real instance, nothing under test is stubbed) · 10 n/a (aggregate counts, no content surface) · 11 ok (admin surface; mobile width checked by Visual round 2, 412 px no horizontal scroll) · 12 ok

## QA
History: round 1 pass at 89f23c7/e4691fd (QA added the came-back-tile example; CI gate red only from an unrelated Heroku-smoke flake). Round 2 (this one) at 2ed95c1.

Tested at 2ed95c1, the PR head: the visual gutter fix e1d6690 plus the S2F-020 main merge. Since round 1, the card changed only the chart's `margin-top` in `_winback.html.erb` and one assertion in `spec/requests/admin_spec.rb`. Everything else in the diff since e4691fd came from main. QA pushed no commits this round. The dev app ran on PORT 3014 with `FEATURE_LAPSED_ANGLERS_ADMIN=admins` and the seeded fixtures, signed in as qa-admin. Screenshots: `/tmp/qa004r2/winback-desktop.png` (1280), `/tmp/qa004r2/winback-mobile.png` (412).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Section with chart ("Active", "Came back"), 4 bucket tiles equal to `AdminMetrics`, "Came back this week" | pass | "the win-back section on the dashboard shows active, lapsed and came-back counts" and QA's "the came-back tile counts returning anglers, not everyone active this week" pass. The new gutter assertion would fail if the style were removed. Browser: the title is "Active & lapsed anglers", the tiles read 21/0/0/0 with came back 0, and `rails runner` `AdminMetrics` returns the same values (series last values Active 21, Came back 0). The legend shows "Active" and "Came back". Tile grid to chart gap is 20 px on desktop and mobile. No horizontal scroll (scrollWidth 1265/397). The section sits after the KPI grid and before New Anglers. |
| 2 | Counts only; non-admin redirected | pass | "the win-back section shows no per-angler details and stays admin-only" passes. Browser: 0 links in `#winback`, no names or emails. |
| 3 | Flag off: no section, no win-back methods called | pass | "the win-back section is hidden when lapsed_anglers_admin is off" passes. This round did not change the guard; round 1 checked flag-unset in the browser. |
| 4 | Engagement heading "Recent sign-ins", same numbers, unflagged | pass | "the engagement page labels the sign-in snapshot as recent sign-ins" passes. |

Checks:
- `spec/requests/admin_spec.rb` + `spec/services/admin_metrics_spec.rb`: 60 examples, 0 failures with `SPEC_CLOCK` default, `utc-midnight`, `month-end`, `year-end` and `leap-day`.
- `CI gate` on 2ed95c1: completed / success. All checks are green, including Tests accompany code, the 4 mutation shards, RSpec (system), Playwright e2e and the Heroku buildpacks smoke (the round 1 flake did not recur).
- No file in the card's diff is in `config/mutation.yml`.
- bin/verify: not re-run this round. The card's own change since round 1 is a 1-line inline style plus 1 assertion. Conflicts round 2 ran the full bin/verify on this exact head: 0 non-system failures, plus rubocop, lint, brakeman and yarn test by hand. CI's RSpec (system) is green.

Verdict: pass

## Conflicts
History: round 1 (2026-12-13), merging main af72274 (S2F-010) into e4691fd, resolved. Round 2 (2026-12-13), merging main 9533772 (S2F-020) into e1d6690, resolved.

### Round 2
- Merged `origin/main` (9533772, S2F-020 WelcomeBack eligibility service plus `users.welcome_back_seen_at`, PR 264) into e1d6690. Merge commit 2ed95c1. No rebase, no force-push.
- Conflicted file: `docs/app_map.yml` only, with one hunk in the `admin` feature's `notes`.
  - This branch wanted to replace "Nothing renders them yet." with a note that the win-back metrics render only in `admin/dashboard/_winback`, behind `lapsed_anglers_admin`, plus the "Recent sign-ins" wording.
  - Main wanted to keep "Nothing renders them yet." and add a sentence about `AnglerActivity.last_active_at(user)` (the single-user form used by WelcomeBack).
  - Resolution: I kept this branch's text, since "Nothing renders them yet" is now false, and appended main's `last_active_at` sentence word for word. The other app_map entries from main (WelcomeBack under the feed feature) merged automatically. `bin/app-map --check` is OK.
- `db/schema.rb` and the migration (`20261213100000_add_welcome_back_seen_at_to_users`) come only from main. This card has no migration. I took main's schema, and the test DB drop, create, load and migrate left it unchanged.
- Semantic check: main adds `WelcomeBack` and `AnglerActivity.last_active_at`, and nothing calls them yet. This card renders the existing `AdminMetrics` win-back aggregates. The two do not overlap. The card's diff against main is identical in every +/- line; only the index lines, hunk offsets and trailing context differ.
- Specs: `spec/requests/admin_spec.rb`, `spec/services/admin_metrics_spec.rb`, `spec/services/welcome_back_spec.rb` and the welcome_back migration spec ran 74 examples with 0 failures.
- bin/verify: 4446 examples, 281 failures. Every failure is in `spec/system/**`, because the sandbox has ChromeDriver 147 and Chrome 158 and the driver download is blocked. That matches round 1. The non-system rspec ran 4165 examples with 0 failures. By hand, rubocop, lint, brakeman (0 warnings) and yarn test (292) all pass.
- `CI gate` on 2ed95c1: completed / success. `RSpec (system)` passed in CI.
- Verdict: resolved

### Round 1

- Merged `origin/main` (af72274, S2F-010 signed one-click unsubscribe, PR 258) into the branch. Merge commit 11f1a70. No rebase, no force-push.
- Files changed on both sides: `docs/app_map.yml` and `e2e/journeys.spec.ts`. Both merged automatically, with no conflict hunks.
  - `docs/app_map.yml`: main added the unsubscribe routes, code, specs and notes to the email feature. This branch changed the `admin` feature's summary, notes and `_winback` partial. Both sets of entries are kept, and `bin/app-map --check` is OK.
  - `e2e/journeys.spec.ts`: main added the "signed unsubscribe" journey at the end of the file. This branch switched the spots and trips journeys to `chooseOption`. Both are kept, and no test was removed or loosened.
- `db/schema.rb` and the migration were changed only by main (`20261212130000_add_email_preferences_to_users`). This card has no migration. The test DB was migrated, and the schema did not change.
- Semantic check: main touches the unsubscribe and email-preference code. This card touches admin views only and reads `AdminMetrics`, so neither side's behaviour overlaps the other's. The card's diff against main is unchanged; only the blob index lines differ.
- Specs: `spec/requests/admin_spec.rb` plus main's unsubscribe, email-preference and migration specs ran 86 examples with 0 failures.
- bin/verify: 4432 examples, 281 failures. Every failure is in `spec/system/**`, because Chrome's driver download is blocked in this sandbox. This is the same as the Dev and QA runs, with 0 non-system failures. By hand, rubocop, lint, brakeman and yarn test (292) all exit 0.
- `CI gate` on 11f1a70: completed / success.

Verdict: resolved

## Risk
History: round 1 auto_merge/low at 11f1a70; round 2 auto_merge/low at e1d6690; round 3 is below.

Verdict: auto_merge
Scored head: 2ed95c1db960736b0a133b666febbc988a278d5e (merge of main 9533772 into e1d6690). Tier: low, 11 structural points (+5 admin views, +6 size), 8 files, 208 lines. Exit code 0.
- Changed-line coverage: 100% (0/0 executable Ruby lines; the diff is ERB, specs, e2e and docs), tier needs 80%. Request specs cover all 4 criteria.
- Specs: `bin/rspec` excluding `spec/system/**` (Chrome cannot start here): 4165 examples, 0 failures, 62 pending. System specs rely on CI.
- `CI gate` on 2ed95c1: completed / success.
- Hard stops: none. No migration of its own, no iOS, no secrets, no spot coordinates; counts only, behind `lapsed_anglers_admin`.
- Sanity check: the merge from main only touched `docs/app_map.yml` for this card; no overlap with the admin views. No raise.
Gaps: none.

## Visual
History: round 1 (2026-12-13) fail at 11f1a70: no gap between the win-back tile grid and the "Weekly active anglers" chart on /admin (desktop and mobile).

Round 2 (2026-12-13). Baseline origin/main 9533772 (port 3037), branch e1d6690 (port 3038), same scratch DB `spot2fish_visual_s2f_004_r2` (seeded on main, migrated on branch), `FEATURE_LAPSED_ANGLERS_ADMIN=admins` on both servers. Main gained S2F-020 (9533772) after round 1; it has no UI, and no page outside /admin differed. Viewports: desktop (Desktop Chrome, 1280) and mobile (Pixel 7, 412). Pages: the default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, admin `/admin`) plus admin `/admin/engagement`, which was added to `ADMIN_PATHS` in a scratch copy of the spec (nothing committed). The comparison ran twice and both runs matched: 20 passed and 2 failed, the 2 being /admin desktop and mobile. Screenshots: `tmp/visual/S2F-004-r2/` (`baseline/`, `run1/`, `run2/`, `branch-winback-{desktop,mobile}.png`, `branch-engagement-{desktop,mobile}.png`).

| Page | Viewport | Runs | Class | Notes |
|------|----------|------|-------|-------|
| /admin | desktop, mobile | 1 and 2 | intended | The new "Active & lapsed anglers" section sits after the KPI grid and before New Anglers/AI Prompts (criterion 1, Design decisions "Placement"). Page height went from 1594 to 2265 on desktop and from 2648 to 3593 on mobile. Both are 20 px more than in round 1, which is the gutter fix. `run1/visual-admin-admin-admin-{desktop,mobile}/admin-{expected,actual,diff}.png` |
| /admin | desktop, mobile | 1 and 2 | fixed (round 1 breakage) | The chart card now sits 20 px below the tile grid in both viewports (measured: `.admin-metric-grid` bottom to `.admin-chart` top = 20). That matches the 1.25rem gutter on growth/funnel. The section is followed by a 40 px gap to the next section, like the other sections. The unmasked crops `branch-winback-{desktop,mobile}.png` show both cards separate, the legend reading "Active" and "Came back", and 12 weekly points. On mobile the sticky app bar overlaps the top of the section in the element crop. That is the crop being taken while scrolled, not a page defect: the full-page `admin-actual.png` shows no overlap. |
| /admin/engagement | desktop, mobile | passed both | intended | The heading changes from "Active anglers" to "Recent sign-ins" (criterion 4), and the diff stays under the 1% threshold. `branch-engagement-mobile.png` shows the same tiles and layout. |
| all other default pages | both | passed both | - | No differences. There was no /profiles noise this time. |

Material 3 and consistency: the section uses the existing `admin-section`, `admin-metric`, `admin-metric--accent` and `admin-chart` classes. On mobile the tiles wrap 2 per row with the accent tile alone. There is no horizontal scroll on mobile (scrollWidth 412 = viewport). Text on the accent tile has good contrast.

Verdict: pass

## Release
- 2026-12-13: PR 262 squash-merged as b0ac961a82e67dca62ff109b8fc9ac65ea667738 (head 2ed95c1). Previous release: v135, commit 95337723049177539dbe7dc087ec60d4f0b25847 (rollback target). Flag lapsed_anglers_admin unset in production. Release-watcher next.

- 2026-12-13 release-watcher: Heroku released the merge as v136 at 07:05:19Z (previous v135, 95337723). Post-deploy gate https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49080014542 FAILED: bin/post-deploy-check passed; Playwright smoke 57 passed, 1 failed (e2e/smoke.spec.ts:147 sign-up journey, flash "confirmation link has been sent" not visible, twice). v135 passed the same gate. Sentry watch not run to term (gate failure ends the watch). The flag was unset in production so flag-off did not apply; `bin/release-watch rollback 135` made release v137 (v135 code) at 07:09:10Z. Post-rollback gate not started: this session cannot dispatch workflows (403); Scott to run smoke.yml with expected_revision=95337723049177539dbe7dc087ec60d4f0b25847 and wait_minutes=5. Fix idea: I-013 (attempt 1 of 2). Release freeze on main until the fix is released.
- Status: rolled_back

- 2026-12-13 release-watcher: Status: released, shipped again in v138 (093292ec, PR 271 / S2F-005). Gate run 49088416208 success, Sentry watch healthy. Flag lapsed_anglers_admin still off.
