---
id: S2F-153
title: Admins see the share of new catches saved with a length or weight, week by week, next to catches per angler who logged
status: in_checks        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/medium
pr: 385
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

## Dev
Round 2 (2026-12-21) fixes the ## Visual findings. Head 1cb2cd0837f101e516c6d4fb078ea883b89a1712 on PR https://github.com/scottmascio2115/spot2fish_v7/pull/385. The branch was brought up to date with a plain merge of origin/main (a5f380db, no force-push).

Answers to ## Visual round 1:
1. Breakage, /admin scrolls sideways on a phone (462px at 412, 463 at 360): fixed. The cause is in the layout, not only in the panel. Under 900px, `.admin` is a column flexbox with `align-items: flex-start`, so `.admin__main` sized to fit its content. That width can never be less than the content's min-content (the "By week" table, about 408px, plus the card padding), so the `m3-table-wrap` never got a narrower box to scroll inside.
   - Fix: `.admin__main { width: 100% }` inside a `max-width: 900px` media query (app/assets/stylesheets/components/_admin.scss). The main column now matches the screen, and the table scrolls inside its card. Desktop is unaffected.
   - Once the table really scrolls, axe flagged `scrollable-region-focusable` (serious) on gates-mobile (CI on 91d0e63d). The panel's wrap now has `tabindex="0" role="region" aria-label="Personal bests by week"`. The admin accessibility gates pass on CI on the later heads.
   - Test: the admin journey in e2e/journeys.spec.ts ("admin: dashboard, analytics, reports queue; everyone else is refused") now checks /admin on journeys-mobile at 360, 390 and the device's 412: `document.documentElement.scrollWidth` must be no wider than the configured viewport. It compares with `page.viewportSize()`, not `window.innerWidth`, because mobile emulation widens the layout viewport to fit overflowing content; with innerWidth the check passed even on the broken build.
     - The check polls, because Chart.js redraws its canvases a moment after a resize. One CI run caught a stale canvas at 360 (379px).
     - A miss names the page parts whose removal makes the page fit.
2. Observation, not this card, not fixed: on the CI desktop runner (1280), /admin is 1284px wide, and the only part whose removal makes it fit is the shared top app bar (`header.m3-app-bar`). The run on 4496e23f reported "fits without: header.m3-app-bar". Locally (Chromium 1243) desktop fits. So the width check runs on phone widths only. Worth a health idea (app bar about 4px too wide at 1280 on CI Chromium 1255).
- Red first:
  - a713831d: `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"` (journeys-mobile) printed `Error: /admin scroll width at a 412px viewport ... Expected: <= 412, Received: 462`.
  - c82bca19, the same command with the CSS fix removed: `/admin scroll width at a 360px viewport ... Received: 463`.
  - Final form of the check, the same command with the pre-fix `_admin.scss` swapped in: `Received: "463px wide; fits without: div.admin, main.admin__main"`.
  - Accessibility gate: CI on 91d0e63d, gates-mobile "admin pages have no serious accessibility violations": `scrollable-region-focusable ... .admin-chart > .m3-table-wrap`.
- Green: the same journey passes on journeys-desktop and journeys-mobile, and `bin/e2e e2e/gates/accessibility.spec.ts -g admin` passes for /admin. Locally the light-theme run fails only on /admin/ai_usage: color-contrast on the Chartkick "Loading..." text, a local timing issue; CI passes it.
- Quick checks (2026-12-21), all passed: `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/verify --fast`, and `bin/rspec spec/requests/admin_spec.rb`.
- `CI gate` on 1cb2cd08: green (completed success; every check passed, including Playwright e2e and the accessibility gates). On 4496e23f an unrelated journey, "trips: create with spots" (journeys-desktop), hit its 2-minute timeout waiting for the second spot row: the known flake I-081. It was not re-run; the next push was green.
- Files this round: app/assets/stylesheets/components/_admin.scss, app/views/admin/dashboard/_personal_bests.html.erb (scroll region attributes), e2e/journeys.spec.ts.
- For the reviewer/visual: the width rule applies to every admin page under 900px. A page whose main column used to be narrower than the screen now fills it. /admin measured exactly 412 on main, so apart from the fixed overflow it should look the same. Re-check /admin mobile.

Round 1:
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/385 (head 9129acb0ac445f4cbee7292e75d6fddb0f107a1a)
- Quick checks (2026-12-21), all passed: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/rubocop`, `bin/app-map --check`, and `bin/changed-lines-coverage --only ruby --base origin/main` (17/17 lines, 4/4 branch arms). Also ran spec/services/admin_metrics_spec.rb, spec/requests/admin_spec.rb and spec/requests/admin/dashboard_spec.rb: 175 examples, 0 failures. The new examples pass with SPEC_CLOCK set to utc-midnight, month-end, year-end and leap-day (12 examples each, all under `travel_to`).
- `CI gate`: still running at hand-off (it had just been pushed).
- Red first (commit 5dd74e97, before any code existed):
  - `bin/rspec spec/services/admin_metrics_spec.rb -e personal`: 8 examples, 8 failures. Each printed `NoMethodError: undefined method 'personal_bests_stats' for an instance of AdminMetrics` or `undefined method 'personal_bests_per_week' for an instance of AdminMetrics`.
  - `bin/rspec spec/requests/admin_spec.rb -e 'personal bests'`: 4 examples, 3 failures. "dashboard shows the personal bests panel ..." printed `expected nil.present? to be truthy, got false`. "... shows zeros with no catches" and "... shows counts only" failed with a NoMethodError on the nil `#personal-bests` section. The member refusal example passed, as it should, since the refusal already existed.
- bin/e2e: did not run here. `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"` fails before the test starts with `browserType.launch: Executable doesn't exist at /opt/pw-browsers/chromium_headless_shell-1255/...`: this sandbox only has build 1243, and the proxy blocks cdn.playwright.dev. CI runs the journey.
- Files: app/services/admin_metrics.rb (PERSONAL_BESTS_* SQL constants, #personal_bests_stats, #personal_bests_per_week, private personal_bests_catches/_weekly_counts/_row), app/views/admin/dashboard/_personal_bests.html.erb (new), app/views/admin/dashboard/index.html.erb (render after smart_catch_form), docs/app_map.yml (admin summary and notes), spec/services/admin_metrics_spec.rb, spec/requests/admin_spec.rb, e2e/journeys.spec.ts.
- For the reviewer:
  - The weekly counts are one `group_by_week` scope reused for 4 queries: all catches, `.where(form)`, `.where(form with a size)` and `.distinct.count(:user_id)`. groupdate zero-fills every week, and the "zeros" specs check this.
  - The view sorts the weeks newest first (`sort_by.reverse_each`).
  - "Catches per angler who logged" is all catches, bite mode included, divided by loggers, the same as bite_mode_stats.
  - No new entry in the app map `code:` list, because the existing `app/views/admin/**` glob already covers the partial.
  - `docs/feature_flags.yml` is not touched, as the card asks.

## Review
History: round 1 (2026-12-21), head 9129acb0: approve, 0 findings.

Round 2 (2026-12-21): merge-base with main 42aab0e3, head 1cb2cd08. Main is now 3cf160cb, and the branch merges into it without conflicts (`git merge-tree`). The re-review covers a5f380db..1cb2cd08 and the merge.

Verdict: approve

No blocking findings.

- Merge a5f380db: `git show --remerge-diff` is empty, so no conflict was resolved by hand. The only content it brings in is main's own (e2e/journeys.spec.ts, spec/requests/account_deletion_spec.rb).
- Visual round 1 breakage: fixed at the root. app/assets/stylesheets/components/_admin.scss:111 sets `.admin__main { width: 100% }` under 900px. `.admin__main` has no padding, and the reset uses `border-box`, so the rule cannot overflow by itself. Desktop is untouched.
- app/views/admin/dashboard/_personal_bests.html.erb:27: the scrolling wrap has `tabindex="0" role="region"` and an aria-label. This answers axe `scrollable-region-focusable`. The label is static text with no user data.
- Test first: a713831d adds the failing e2e width check before the CSS fix in 91d0e63d. `## Dev` records the red output at 412 and 360, and the axe red that came before the tabindex change.
- The check (e2e/journeys.spec.ts, admin journey):
  - It compares `scrollWidth` with the configured viewport, not `innerWidth`. That is right under mobile emulation.
  - It polls past the Chart.js redraws.
  - It ends on the configured width, so the rest of the journey runs at the device viewport.
  - Its diagnostics hide each element and restore it in the same evaluate.
  - It does not loosen any existing assertion.
- Scope: the SCSS rule goes against the card's "No new SCSS", but it only fixes the overflow this card caused, which ## Visual required. Every admin page under 900px now gets a main column as wide as the screen, which is what it showed before on main for /admin.
- `CI gate` on 1cb2cd08: completed, success.
- Criteria 1-4 and the round 1 conclusions still hold. The ## QA test commit 1af08bd6 is unchanged.

Optional:
- The width check covers /admin only. The layout rule also changes /admin/analytics, /admin/reports and /admin/email_prospects on phones. A loop over `adminPaths` at the device width would cover them cheaply. Visual's re-check should look at them.
- `_admin.scss` is not listed under the `admin` feature in docs/app_map.yml. The gap existed before this card, and `--check` passes.

Review-only principles: 1 ok · 2 n/a · 3 ok (no new disables) · 4 n/a · 5 n/a · 6 n/a · 7 ok (aggregations stay in AdminMetrics) · 8 n/a · 9 ok (the width check failed at 412 and 360 before the fix, and nothing is stubbed) · 10 n/a (counts only) · 11 ok (phone width now checked in the e2e admin journey on journeys-mobile at 360/390/412; no system spec added) · 12 ok

## QA
History: round 1 (2026-12-21), head 9129acb0, then QA test-only commit 1af08bd6: pass. Round 2 (2026-12-21) below, head 1cb2cd08 (after the phone overflow fix). QA pushed no commits this round.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | `personal_bests_stats` | pass | The "personal bests" examples in spec/services/admin_metrics_spec.rb (the developer's plus QA's round-1 edges) pass |
| 2 | `personal_bests_per_week` | pass | Same spec file: 12 weeks, zero weeks, at most 4 queries, and QA's weekly rounding and oldest-week edge examples, all pass |
| 3 | `/admin` panel | pass | Request specs pass. `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"` passes on journeys-desktop and journeys-mobile, including the new width check at 360/390/412. Manual run on PORT=3062 as the dev admin (Pixel 7): the panel shows 4 tiles and 12 rows, newest first (December 21, 2026). The page is 360 wide at a 360 viewport. The "By week" table (408px) scrolls inside its 294px wrap. The wrap takes focus (tabindex 0), and the arrow and End keys scroll it. Screenshot /tmp/s2f153_qa/r2/personal-bests-360.png |
| 4 | Member refused, counts only | pass | `bin/e2e e2e/pages.spec.ts -g "admin pages are refused to a member"` passes, and so does "personal bests panel shows counts only". Manual run: the member is sent to `/` with no `#personal-bests`, and a signed-out visitor is sent to `/users/sign_in` |

Other admin pages on a phone, with the new `.admin__main { width: 100% }` rule under 900px. I checked all 11 admin GET pages at 360, 390 and 412 (Pixel 7 emulation, dev seed):
- Every page has `scrollWidth` equal to the viewport, and the main column runs 12px to (viewport - 12px).
- To compare with main, I loaded each page a second time with the rule turned off (`width:auto`).
  - ai_usage, engagement, funnel, growth and reports: no change.
  - /admin, /admin/top_users and, at 360, new_users and last_logged_in: these already overflowed without the rule (463, 504 and 381). They now fit, and their tables scroll inside `m3-table-wrap`.
  - /admin/messages and /admin/email_prospects: the main column was narrower than the screen (326 and 243 wide). It now fills the screen. The headings, the table header and the email field with the "Add Prospect" button look right. Screenshots: /tmp/s2f153_qa/r2/pixel7-360_admin_{messages,email_prospects,top_users,reports}-top.png
- Desktop at 1280: unchanged, the main column is 971 wide and nothing overflows.

Observation, not this card's: from 768 to 1000px wide (a desktop context, not mobile), every page scrolls sideways to 1148px. That includes /feed and /spots, which this diff does not touch. The cause is the shared top app bar (`nav.m3-app-bar__nav` and the account buttons extend past the right edge). It is the same app bar issue that ## Dev reports at 1280 on CI. Worth a health idea.

Time: `bin/rspec spec/services/admin_metrics_spec.rb spec/requests/admin_spec.rb -e personal` gives 19 examples, 0 failures, both with no `SPEC_CLOCK` and with utc-midnight, month-end, year-end and leap-day.

Test value: `CI gate`, `Tests accompany code` and `Playwright e2e` are all green on 1cb2cd08. The new width check was shown red before the CSS fix (## Dev: 462/463 received). Neither `_admin.scss` nor `admin_metrics.rb` is listed in `config/mutation.yml`. One gap remains (optional, also raised in ## Review): the width check in the e2e journey covers /admin only, while the layout rule applies to every admin page. I checked those pages manually above.

Ran:
- `bin/verify --fast`: exit 0.
- `bin/spec-for --no-system` over the card's 6 files: 215 examples, 0 failures. A bare `bin/spec-for` found no mapped changes against the updated origin/main, so I passed the files explicitly.
- The full `bin/verify` was not run; `CI gate` covers it.

Verdict: pass

## Visual
History: round 1 (2026-12-21), head 1af08bd6: fail (mobile /admin scrolls sideways).

Covered: the default list (guest `/`, `/discover`; angler feed (fixed seed/anchor), `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`; admin `/admin`) on desktop (Desktop Chrome, 1280) and mobile (Pixel 7, 412). The diff renders only `/admin`, which is already in the list, so no VISUAL_PATHS. Baseline origin/main 42aab0e3 and branch 1af08bd6 on the same scratch DB (spot2fish_visual_s2f_153), seeded on main. Compared twice: both runs gave the same 2 failures with byte-identical actual images; 18 of 20 pages unchanged.

| Page | Viewport | Class | What |
|---|---|---|---|
| /admin | desktop | intended | New "Personal bests" section after "Smart catch form": hint, 4 tiles (Form catches 62, With a length or weight 62, Share with a size 100%, Catches per angler who logged 3.0) and the "By week" card with a 5-column `m3-table`, 12 rows newest first (Dec 21, 2026 at the top). Criterion 3: "shows a 'Personal bests' panel with the 7-day tiles and a weekly table ... newest week first". Matches the neighbouring Bite reports panel; M3 styling intact. The page below grows by 941px. |
| /admin | desktop | noise | Everything below the panel differs by 33k anti-aliased pixels at the best whole-pixel offset: the panel is 901.56px tall, so the rest of the page lands on a half pixel. Same content, same layout. |
| /admin | mobile | intended | Same panel: tiles in 2 columns, the table's headers wrap ("CATCHES PER ANGLER WHO LOGGED" on 4 lines), dates on 2 lines. |
| /admin | mobile | **breakage** | The whole page scrolls sideways. The screenshot is 462px wide instead of 412 (main: 412). Every admin section, from the "Dashboard" header and the first metric tiles down to Tools, is now 450px wide. The right column of tiles and the table run about 50px past the right edge of the screen, and the top app bar ends at 412px (see visual-mobile-top-overflow-crop.png). Cause, checked in the live page: the "By week" table's min-content width is 408px, and inside `.admin-chart` (1.25rem padding) that makes the section at least 450px. The `m3-table-wrap` does not shrink to scroll inside the card. Removing only the `<table>` from the response brings scrollWidth back to 412. Removing the tiles or the hint does not. Also 463 at 360px and 462 at 390px, where main fits exactly (360/390). Note on ## QA: QA's 390px observation ("whole /admin page scrolls sideways ... from the admin header and first metric section") is this panel. On origin/main /admin does not overflow at 360, 390 or 412. |

New-page check (Material 3, the rest of the app): on desktop the panel is consistent with Bite reports and Blog views (the same `admin-metric` tiles, an `admin-chart` card, an `m3-table` with uppercase labelled headers). Labels and contrast are fine. The only issue is the mobile width above.

Screenshots: /mnt/project-files/feature-loop-2026-12-21/S2F-153/ (visual-admin-{desktop,mobile}-{expected,actual,diff}.png, visual-panel-desktop-crop.png, visual-panel-mobile-crop.png, visual-mobile-top-overflow-crop.png).

Hint for the developer (not a design decision): the existing tables (`_blog_views`) sit directly in the section, not inside `.admin-chart`. Either do the same, or make the wrap able to shrink (for example `min-width: 0` / `max-width: 100%` on the chart card, or shorter headers such as "Per angler"). Then re-check `document.documentElement.scrollWidth` at 360/390/412 on /admin.

Verdict: fail

## Risk
History: none earlier.
Verdict: auto_merge
Head scored: 1af08bd62bdf5957ef08611ba3b976793eae90a2 (includes QA test-only commit)
- Tier medium, 32 structural points: +5 admin (app/services/admin_metrics.rb, _personal_bests.html.erb, index.html.erb), +15 raw_coordinates flag on _personal_bests.html.erb (script regex; the panel renders counts only, request spec "personal bests panel shows counts only" asserts no coordinates), +12 size (7 files, 450 lines).
- Changed-line coverage 100.0% (17/17); tier needs 90%.
- Specs: bin/rspec excluding system specs (cloud session, no Chrome): 5543 examples, 0 failures, 63 pending (Azurite etc.). System specs rely on CI.
- CI gate on 1af08bd6: completed success; all check runs green (RSpec system, Playwright e2e, Tests accompany code, Brakeman, gitleaks).
- Hard stops: none. Gaps: 0. Sanity check: no raise (no new route, no flag read, no migration, no docs/feature_flags.yml edit).
