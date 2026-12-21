---
id: S2F-153
title: Admins see the share of new catches saved with a length or weight, week by week, next to catches per angler who logged
status: ready_to_release        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 1, refine: 0 }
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk
History: round 1 auto_merge/medium on 1af08bd6.
Verdict: auto_merge
Head scored: 1cb2cd0837f101e516c6d4fb078ea883b89a1712 (after visual fix and main merge)
- Tier medium, 32 structural points: +5 admin (admin_metrics.rb, _personal_bests.html.erb, index.html.erb), +15 raw_coordinates (script regex hit the word "coordinates" in the partial's comment; the panel renders counts only, asserted by the request spec), +12 size (8 files, 490 lines).
- Changed-line coverage 100.0% (17/17); tier needs 90%.
- Specs: bin/rspec excluding system specs (cloud session, no Chrome): 5548 examples, 0 failures, 63 pending. A first run reported "1 error outside of examples" with 0 failures; a clean rerun with a fresh coverage dir had none (flaky, not reproduced). System specs rely on CI.
- CI gate on 1cb2cd08: completed success; all check runs green (RSpec system, Playwright e2e, Tests accompany code, Brakeman, gitleaks).
- Hard stops: none. Gaps: 0. No raise (no route, flag read, migration or feature_flags.yml edit).
- Note: origin/main (3cf160cb) is not an ancestor of this head; main moved after the merge, so the releaser must re-check catch-up (bin/catch-up-check).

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
History: round 1 (2026-12-21), head 9129acb0: approve, 0 findings. Round 2 (2026-12-21), base 42aab0e3, head 1cb2cd08: approve, 0 findings (phone overflow fix, width check written first).

Round 3 (2026-12-21): catch-up merge 50943779 of main 88bf2926.

Diff identity: same (old base 42aab0e3, old head 1cb2cd08, new main 88bf2926, new head 50943779).
- `bin/catch-up-check` exits 1. Its only reason is e2e/journeys.spec.ts, which main (S2F-130) also edited. docs/app_map.yml is allowed as a shared registry.
- For every file, the card's diff is identical apart from line offsets: `git diff 42aab0e3 1cb2cd08` against `git diff 88bf2926 50943779`, with `index` and `@@` lines left out. That covers _admin.scss, admin_metrics.rb, _personal_bests.html.erb, index.html.erb, both spec files, and the card's added and removed lines in app_map.yml and journeys.spec.ts. The journeys hunks are byte-identical apart from moving from @@ -1266 to @@ -1347.
- Main's side of journeys.spec.ts is intact. Main's own diff to the file (`git diff 42aab0e3 88bf2926`) has exactly the same +/- lines as what the merge brought into the branch (`git diff 1cb2cd08 50943779`). The merged file has the `logCatchThroughForm` helper (line 26) and its 2 call sites, the "logbook: delete a catch" journey (line 1238), and no conflict markers. `git show --remerge-diff 50943779` is empty, so nothing was resolved by hand.

Verdict: approve (round 2's verdict stands)

No blocking findings.

- `CI gate` on 50943779: in_progress at the time of review. It must finish green before merge, per docs/ci.md. Pending is not a pass.

Review-only principles: 1 ok · 2 n/a · 3 ok · 4 n/a · 5 n/a · 6 n/a · 7 ok · 8 n/a · 9 ok · 10 n/a · 11 ok · 12 ok (all unchanged from round 2: the diff is identical)

## QA
History: round 1 (2026-12-21), head 9129acb0 + QA test-only commit 1af08bd6: pass. Round 2 (2026-12-21), head 1cb2cd08 (phone overflow fix; all 11 admin pages checked at 360/390/412): pass. Round 3 (2026-12-21) below, head 50943779 (catch-up merge of main's S2F-130). QA pushed no commits this round.

Catch-up check: `git show --remerge-diff 50943779` is empty (no hand-resolved conflict). `git diff 1cb2cd08 50943779` over app/, lib/, config/, db/ touches nothing; the only non-test change is main's own 2 lines in docs/app_map.yml. origin/main is an ancestor of the head.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | `personal_bests_stats` | pass | spec/services/admin_metrics_spec.rb "personal bests" examples (developer's + QA round-1 edges) pass |
| 2 | `personal_bests_per_week` | pass | Same file: 12 weeks, zero weeks, at most 4 queries, weekly rounding and oldest-week edge, all pass |
| 3 | `/admin` panel | pass | spec/requests/admin_spec.rb pass. `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"`: passes on journeys-desktop (18.8s) and journeys-mobile (21.7s), the latter including the phone-width check at 360/390/412 (scrollWidth <= configured viewport) |
| 4 | Member refused, counts only | pass | `bin/e2e e2e/pages.spec.ts -g "admin pages are refused to a member"` passes; "personal bests panel shows counts only" passes |

Time: `bin/rspec spec/services/admin_metrics_spec.rb spec/requests/admin_spec.rb` 170 examples, 0 failures; `-e personal` 19 examples, 0 failures with SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.

Test value: unchanged from round 2 (no app or spec change since 1cb2cd08). On 50943779 every completed check is green (RSpec, RSpec system, Playwright e2e, Tests accompany code, Changed JS lines are tested, Brakeman, gitleaks and the rest); `CI gate` was still in progress when this was written, so the orchestrator must read it before gate 2. No file in config/mutation.yml is touched.

Ran: `bin/verify --fast` (exit 0); `bin/spec-for --no-system` over the card's 6 files (215 examples, 0 failures). Full `bin/verify` not run; `CI gate` covers it.

Verdict: pass

## Visual
History: round 1 (2026-12-21), head 1af08bd6: fail (/admin scrolled sideways on a phone, 462px at 412).

Round 2 (2026-12-21): branch head 1cb2cd08 compared with origin/main 3cf160cb. The two main commits the branch lacks are test-only, so they change no pixels. Both ran on one scratch DB (spot2fish_visual_s2f_153_r2, seeded on main), on port 3081, in worktree /home/user/wt/S2F-153-visual.

Covered:
- The default list on desktop (Desktop Chrome, 1280) and mobile (Pixel 7, 412): guest `/` and `/discover`; angler feed (fixed seed and anchor), `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`; admin `/admin`.
- Because the new `.admin__main { width: 100% }` rule applies to every admin page under 900px, also every other admin GET page, signed in as admin, on both viewports: `/admin/{ai_usage,engagement,funnel,growth,top_users,new_users,last_logged_in,messages,email_prospects,reports}`. These went through a scratch spec that was never committed, since VISUAL_PATHS signs in as an angler.
- Each admin page's `scrollWidth` and the main column's box at 360, 390 and 412, on main and on the branch.

I compared twice. Both runs gave the same 4 failures with byte-identical actual images, and the other 38 screenshots match main.

| Page | Viewport | Class | What |
|---|---|---|---|
| /admin | desktop | intended | New "Personal bests" section after the smart catch form: hint, 4 tiles (62 / 62 / 100% / 3.0) and the "By week" `m3-table`, 12 rows, newest first (December 21, 2026). Criterion 3. It looks the same as round 1 and is consistent with Bite reports and Blog views. |
| /admin | desktop | noise | The page below the panel moves down by 941px. At the best whole-pixel offset, 33k pixels differ because of anti-aliasing (the panel's height is fractional). The content is identical (visual-desktop-below-panel-noise.png). |
| /admin | mobile 412 | intended | Same panel. The tiles sit in 2 columns. The "By week" table (408px of content) now scrolls sideways inside its 346px wrap, and its last column shows cut at the card's edge, which tells you it scrolls. Scrolled to the end at 360, every column, including "Catches per angler who logged", is readable (visual-panel-360-table-scrolled.png). The page is 412 wide, the same as main. **Round 1's breakage is fixed.** |
| /admin | mobile 412 | noise | Above the panel, 946 pixels differ by at most 2 grey levels (sub-pixel text rendering). Nothing visible. |
| /admin/top_users | mobile 412 | intended (side effect of the fix, an improvement) | On main this page already scrolled sideways (505px screenshot at 412, 504 at 360 and 390). On the branch the page is 412 wide, and the 4-column table scrolls inside its `m3-table-wrap` (overflow-x auto, 492px of content). EMAIL and SPOTS are reached by scrolling the table (visual-top-users-360-table-scrolled.png). This is how the app's tables are meant to behave on a phone. |
| /admin/top_users | desktop and mobile | noise | Users tied at 25 spots come out in a different order (Local, Maurice, Kieth vs Maurice, Leone, Admin). The rows are the same and the styling is the same. The branch does not touch `dashboard#top_users`, the order is the same in both branch runs, and it changes with the server boot, so the tie-break is not stable. |

Phone widths, all 11 admin pages, `scrollWidth` at 360 / 390 / 412:
- Main: `/admin/top_users` overflows at every width (504/504/505). `new_users` and `last_logged_in` overflow at 360 (381). The others fit.
- Branch: every page equals the viewport at every width. The main column runs from 12 to (viewport - 12) on every page.
- `/admin/messages` and `/admin/email_prospects` had a main column narrower than the screen on main (12-326 and 12-243). It now fills the screen. Their mobile screenshots still pass against main (under 1%). At 360 the heading, the table header, the email field and the filled "Add Prospect" button all look right (visual-messages-360-main.png, visual-email-prospects-360-main.png).
- ai_usage, engagement, funnel, growth and reports: no visible change.

New-panel check (Material 3, the rest of the app): the tiles, the outlined `admin-chart` card and the `m3-table` with uppercase headers match the neighbouring panels. Contrast and labels are fine. The table wrap now has `tabindex="0"`, `role="region"` and an aria-label, so it can be scrolled with the keyboard. No overlap, clipping or lost styling on any captured page.

Observations, not breakage:
- The `m3-table-wrap`s that now really scroll on phones (top_users, new_users and last_logged_in at 360) have no tabindex. Their rows contain links, so the region can still be reached by keyboard. This is not a regression; the whole page used to scroll instead.
- The top_users ordering among tied counts is not deterministic. The tie-break belongs to the dashboard query, not this card. Possible health idea.

Screenshots: /mnt/project-files/feature-loop-2026-12-21/S2F-153/round2/
- visual-admin-{desktop,mobile}-{expected,actual,diff}.png
- visual-top-users-{desktop,mobile}-{expected,actual,diff}.png
- visual-panel-desktop-crop.png, visual-panel-mobile412-crop.png
- visual-panel-360.png, visual-panel-360-table-scrolled.png (in this element capture, the sticky app bar is stitched over the tiles; the live page does not do this)
- visual-top-users-360-table-scrolled.png
- visual-messages-360-main.png, visual-email-prospects-360-main.png
- visual-desktop-below-panel-noise.png

Verdict: pass

## Risk
History: round 1 auto_merge/medium on 1af08bd6; round 2 auto_merge/medium on 1cb2cd08; round 3 below.
Verdict: auto_merge
Head scored: 509437798625fac58795f6113849f6b667713c44 (catch-up merge of main)
- Tier medium, 32 structural points: +5 admin (admin_metrics.rb, _personal_bests.html.erb, index.html.erb), +15 raw_coordinates (script regex hit the word "coordinates" in the partial; the panel renders counts only, asserted by the request spec), +12 size (8 files, 490 lines).
- Changed-line coverage 100.0% (17/17); tier needs 90%.
- Specs: bin/rspec excluding system specs (cloud session, no Chrome): 5638 examples, 0 failures, 63 pending (Azurite etc.). System specs rely on CI.
- CI gate on 50943779: completed success; every check run green (RSpec system and non-system, Playwright e2e, Brakeman, Tests accompany code, gitleaks, runtime smoke, and the rest).
- Hard stops: none. Gaps: 0. No raise (no route, flag read, migration or feature_flags.yml edit).

## Conflicts
- 2026-12-21 catch-up 1 (merge 50943779): no textual conflicts. `git merge origin/main` auto-merged two files both sides touched:
  - `docs/app_map.yml` (shared registry): card added the personal-bests panel files to admin; main (S2F-126, S2F-132, S2F-130) added `spec/services/feed_sources_spec.rb` and `spec/routing/native_variant_sweep_spec.rb`. Both sides' entries are kept.
  - `e2e/journeys.spec.ts`: card added the "Personal bests" check to the admin journey; main (S2F-130, #387) pulled the logbook's catch form into the file-level `logCatchThroughForm` helper and added the "logbook: delete a catch" journey. Hunks don't overlap, and both are kept unchanged.
- Quick check: `spec/services/admin_metrics_spec.rb` + `spec/requests/admin_spec.rb` 170 examples, 0 failures; `bin/verify --fast` passed (2419 examples, 0 failures, 63 pending: Azurite/env skips); `yarn typecheck` clean; `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard|logbook: delete a catch|logbook: a private catch stays private"` (PORT=3062) 6/6 passed, desktop + mobile.
- Catch-up: not clean (old base 42aab0e3, old head 1cb2cd08, new main 88bf2926, new head 50943779). `bin/catch-up-check` reasons: "main changed e2e/journeys.spec.ts, which the card's diff touches"; "the card's diff of e2e/journeys.spec.ts differs after the catch-up"; (registry docs/app_map.yml changed on both sides: allowed).
- Verdict: resolved
