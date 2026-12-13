---
id: S2F-004
title: /admin shows weekly active anglers, lapsed anglers (30/60/90+ days) and how many came back
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 2, refine: 0 }
risk: auto_merge/low
pr: 262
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
History: round 1 approve at 89f23c7 (0 findings, 4 optional nits). Round 2 approve at 11f1a70 (0 findings; merge of main clean, QA's e4691fd spec strengthens criterion 1). Round 3 is below.

Verdict: approve

Round 3 re-check at head e1d6690 (PR 262 head), the fix for the `## Visual` round 1 breakage. The only change since 11f1a70 is e1d6690 (2 files, +3/-1). `CI gate` on e1d66909: completed / success.

Findings: none blocking.

- `app/views/admin/dashboard/_winback.html.erb:22-23`: the chart card now has `style="margin-top: 1.25rem;"`, the same inline gutter `growth.html.erb:31` and `funnel.html.erb:33` already use after a metric grid. No new SCSS or JS, which matches the Design decisions; the ERB comment states why. It fixes exactly the Visual finding and nothing else.
- `spec/requests/admin_spec.rb:174-175`: the criterion 1 example now asserts `.admin-metric-grid + .admin-chart` carries the margin-top. Without the fix the `style` attribute is nil and the expectation errors, so the assertion fails without the change. It is added to an existing example; nothing is loosened or removed.
- Scope: whole branch diff against main is still the 8 files reviewed in rounds 1 and 2. No new files, so `docs/app_map.yml` needs no update.

Optional (carried over, still open): the unawaited `select.evaluate` before `select.click()` in `e2e/support/journey.ts:101`; the "one time in six" comment at `e2e/support/journey.ts:99` versus "20 of 20"; the PR body attribution line.

Review-only principles: 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 ok · 8 n/a · 9 ok (the new margin assertion fails without the fix) · 10 n/a · 11 ok (Dev checked 412 px; request-level layout assertion, no new system spec needed for an unchanged admin surface) · 12 ok

## QA
History: round 1 (this one), no earlier rounds.

Tested at heads 89f23c7 and e4691fd. e4691fd is QA's test-only commit and adds one example to `spec/requests/admin_spec.rb`. The dev app ran on PORT 3014 with `FEATURE_LAPSED_ANGLERS_ADMIN=admins`, then with it unset, using the seeded QA fixtures (signed in as qa-admin and as qa-angler). Screenshots: `/tmp/qa004/winback-desktop.png`, `/tmp/qa004/winback-mobile.png`.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Section with chart ("Active", "Came back"), the 4 bucket tiles matching `AdminMetrics`, and "Came back this week" | pass | "the win-back section on the dashboard shows active, lapsed and came-back counts" passes (bucket values [2,1,1,1], came back 1, placed after the KPI grid and before New Anglers). QA added "the came-back tile counts returning anglers, not everyone active this week": the old fixture had Active = Came back = 1 this week, so a tile reading the "Active" series survived. Mutating the code that way now fails the new example (expected "1", got "2"). Manual check: as qa-admin the tiles read 21/0/0/0 and came back 0, equal to `AdminMetrics` from `rails runner`; one canvas with legend "Active" and "Came back"; no horizontal overflow at 390 px. |
| 2 | Counts only; non-admin redirected | pass | "the win-back section shows no per-angler details and stays admin-only" passes (names, emails, profile/user paths, a/table/tr/li all absent with an angler in every bucket). Browser: 0 links in `#winback`; qa-angler opening /admin lands on `/` with no section. |
| 3 | Flag off: no section and no win-back methods called | pass | "the win-back section is hidden when lapsed_anglers_admin is off" passes (spied real instance, none of the 4 methods received). Mutating the guard to `true` fails it. Browser with the env var unset (the production default): no `#winback`, and the server log has no win-back (`last_active`/weekly) queries. |
| 4 | Engagement "Active anglers" becomes "Recent sign-ins" (same numbers, unflagged) | pass | "the engagement page labels the sign-in snapshot as recent sign-ins" passes (tiles equal `active_users_snapshot`). Browser: section titles are ["Recent sign-ins"] both with the flag set to admins and with it unset. |

Checks:
- Tests accompany code, RSpec (both shards), Playwright e2e and the mutation shards are all green on e4691fd.
- Not in `config/mutation.yml`: no file in the diff.
- bin/verify: 4375 examples. The 281 failures are all `spec/system/**`, because Chrome cannot start in this sandbox; CI's `RSpec (system)` is green. Run by hand: app-map --check, rubocop, lint, brakeman and yarn test all exit 0.
- `CI gate` on e4691fd is red, and the only failure is `Heroku buildpacks build, release and web`. The failing check is `FAILED: before the request no job has ever been stored` (`script/runtime_smoke/heroku_image_stage.rb:342`) at 03:42:02. `sweep_failed_jobs` in `config/recurring.yml` runs "every hour at minute 42", so the in-Puma scheduler stored a job just before the assertion. The same check passed on 89f23c7, and e4691fd only adds a spec. This is a clock-boundary flake in the smoke script, unrelated to this card. It needs a fix, such as asserting on non-recurring jobs or `class_name = 'UnfurlLinkJob'`, before the gate can be green. Do not re-run it hoping for green.

Unhappy paths: signed out and non-admin are both redirected by `Admin::BaseController`. Flag unset hides the section. With no data the section still renders (the series always has 12 weekly keys). Mobile width is fine. No `:app` variant or iOS work applies (admin only, `ios: false`).

Verdict: pass. The card's behaviour meets all 4 criteria. Merge is still blocked by the unrelated Heroku-smoke flake that makes `CI gate` red on e4691fd.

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
History: round 1 (this one), no earlier rounds.

Verdict: auto_merge
Scored head: 11f1a70. Tier: low, 11 structural points (+5 admin views, +6 size), 8 files, 205 lines.
- Changed-line coverage: 100% (0/0 executable Ruby lines; the diff is ERB, specs, e2e and docs), tier needs 80%. Request specs cover all 4 criteria.
- Specs: `bin/rspec` excluding `spec/system/**` (Chrome cannot start here): 4151 examples, 0 failures. System specs are covered by CI.
- `CI gate` on 11f1a70: completed / success, no failed checks.
- Hard stops: none (exit code 0). No migration, no iOS, no secrets, no spot coordinates; the section renders counts only and is behind `lapsed_anglers_admin`.
- Sanity check: the `_winback` partial shows aggregate counts only, with no links or per-angler rows (spec asserts this). No raise.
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
