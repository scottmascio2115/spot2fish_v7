---
id: S2F-164
title: Admins see how many signups came from shared catch links
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/low
pr: 407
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

## Privacy
Re-checked 2026-12-24 at head d7ad7a95 on main 87835a6b: **pass** still holds, 0 findings (recorded by the orchestrator).

Privacy audit 2026-12-23, PR 407, head 60208c29 on main 85343cba: **pass**, 0 findings (recorded by the orchestrator from the auditor's report). The panel shows four counts only and stays behind admin auth.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: approve (gate 1 round 1): 3 observable criteria with Verify paths, counts only, the smallest metric strategy asks for; judge added one hint line
- 2026-12-22 risk: auto_merge/low on d2d97d5c (11 points, changed-line coverage 7/7, 0 gaps, no hard stops, CI gate success); re-score after catch-up
- 2026-12-22 conflict-resolver: PR 407 head `d2d97d5c` merged as `0733542f` into `card/S2F-168-171-172-164-batch` (head `0733542f`, on PR 434's `6f0b77eb`), no conflicts, no lines lost; quick checks and journeys pass, system specs left to CI; original branch untouched
- 2026-12-23 reviewer: approve in batch A (PR 437, head `aee1f63f`), 0 findings; this card's lines unchanged; `CI gate` green on that head
- 2026-12-23 qa: batch A pass at `aee1f63f` (PR 437): counts sign-ups without the signal, not those with it
- 2026-12-23 conflict-resolver: batch A (PR 437) caught up with main `a290526f` (PR 438): head `a46a1e43`, no conflicts, no lines of ours changed; quick checks and journeys pass, trips included; catch-up not clean (`config/initializers/sentry.rb`, `spec/initializers/sentry_spec.rb`, `e2e/journeys.spec.ts`)
- 2026-12-23 reviewer: approve batch A's catch-up (PR 437, head `a46a1e43`, main `a290526f`), 0 findings; this card's lines unchanged; `CI gate` green on that head
- 2026-12-23 qa: batch A pass (round 2) at `a46a1e43` (PR 437, caught up with PR 438): counts re-checked with the signal on and off
- 2026-12-23 risk-scorer: batch A (PR 437, head `a46a1e43`, main `a290526f`): auto_merge/high, changed lines 49/49, 0 gaps, no hard stop, `CI gate` success
- 2026-12-23 conflict-resolver: merged `main` `85343cba` (S2F-204), one conflict in `spec/requests/admin_spec.rb`, both panels kept; head `60208c29` pushed. Catch-up not clean, card lines unchanged; quick checks passed.
- 2026-12-23 visual: pass (round 2) at `60208c29` against main `85343cba`: only `/admin` changes, by the new panel; "Catches sent late" identical to main; desktop and phone, light and dark
- 2026-12-23 reviewer: changes (round 2) at `60208c29` (PR 407 on its own, main `85343cba`): code has no finding, our lines unchanged, both panels whole; `CI gate` red on one order-dependent test that main has too (`spot_seeder_spec.rb:23`). Re-run the job and the gate, no code change
- 2026-12-23 qa: pass (round 3) at `60208c29` (PR 407 alone, main `85343cba`): all 3 criteria, both panels right together; `CI gate` still red on that head and needs its re-run
- 2026-12-23 risk-scorer: `60208c29` (PR 407 alone, main `85343cba`): **red**/low, `CI gate` failed on one non-system example (`spot_seeder_spec.rb:16`, `GeocodeSpotJob` enqueued), not in this card's files; changed lines 7/7, 0 gaps, no hard stop
- 2026-12-24 conflict-resolver: merged `main` `d770072b` (gem updates, PRs 430 and 441), no conflicts; head `f559c48a` pushed. Catch-up not clean (`app/services/admin_metrics.rb`, `spec/requests/admin_spec.rb`), card lines unchanged; quick checks and `bundle-audit` passed.
- 2026-12-24 conflict-resolver: merged `main` `87835a6b` (PRs 454, 457, 447), no conflicts; head `d7ad7a95` pushed. Catch-up clean, card lines unchanged; card specs, app map and `bundle-audit` passed, the rest left to CI.
- 2026-12-24 reviewer: approve (round 3) at `d7ad7a95` (PR 407, main `87835a6b`): 0 findings, our lines unchanged, round 2's red gate settled by S2F-186; `CI gate` green on that head
- 2026-12-24 qa: pass (round 4) at `d7ad7a95` (PR 407, main `87835a6b`): all 3 criteria, same figures as round 3, both panels right together; `CI gate` green on that head
- 2026-12-24 risk-scorer: `d7ad7a95` (PR 407, main `87835a6b`): auto_merge/low, changed lines 7/7, 0 gaps, no hard stop, `CI gate` success
- 2026-12-24 visual: pass (round 3) at `d7ad7a95` against main `87835a6b`: only `/admin` changes, by the new panel; "Catches sent late" identical to main; desktop and phone, light and dark
- 2026-12-24 release-watcher: **released** as v293 (04:12:52Z, `8b39db92`); post-deploy gate success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51507138626), Sentry watch healthy to 04:44:09Z (weak evidence: no error event since 12-17, no test error seen). The new counts on `/admin` were not viewed live

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/407, head `8a3c60f0f97a4696f99d4dc1d0b058898b9b0386`
- `CI gate`: green on that head (2026-12-22).
- Quick checks on that head, 2026-12-22: `bin/verify --fast` (2433 examples, 0 failures, 63 pending; the ones seen in the output need Azurite), `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/changed-lines-coverage --only ruby` (7 of 7 lines, no conditionals changed). `yarn test` not run by hand: no JS touched.
- `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day: both spec files green (181 examples each).
- `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard"`: 2 passed (desktop, mobile). `bin/e2e e2e/pages.spec.ts -g "admin pages are refused"`: passed (existing test, unchanged). Playwright's missing build 1255 was symlinked to the installed 1243 in `/tmp/pwb-s2f164`.

Red first (commit 0a1f2bb5; `bin/rspec spec/services/admin_metrics_spec.rb spec/requests/admin_spec.rb -e 'shared catch signups' -e catch_share_signup_stats`, 11 examples, 9 failures):
- unit, all 5 "catch_share_signup_stats ..." examples: `NoMethodError: undefined method 'catch_share_signup_stats' for an instance of AdminMetrics`
- request, "dashboard shows the shared catch signups panel": ``expected `nil.present?` to be truthy, got false``
- request, "shared catch signups shows zeros" and "shows counts only": `NoMethodError: undefined method 'css' for nil`
- request, "shared catch signups hint says what is and is not counted": `NoMethodError: undefined method 'at_css' for nil`
- e2e, `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard"`, both viewports: `Error: expect(locator).toBeVisible() failed ... locator('#catch-share-signups').getByRole('heading', { name: 'Shared catch signups' }) ... element(s) not found`
- Not red first: the two refusal examples (member, signed out) passed before the code, as they guard behaviour that already existed.

Files: `app/services/admin_metrics.rb`, `app/views/admin/dashboard/_catch_share_signups.html.erb` (new), `app/views/admin/dashboard/index.html.erb`, `docs/app_map.yml`, `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `e2e/journeys.spec.ts`.

For the reviewer:
- The hint says "Counting started on December 22, 2026" instead of a card id. That is the day PR 397 (S2F-163) was merged; if that release is rolled back and ships on another day, the date in the partial and its spec must change.
- "Active" means active at any time, not only in the last 7 days, as the card says "of that total".
- No existing panel-order assertion had to move: the new panel sits between bite reports and blog views, and the new spec pins it right before blog views.

## Review
Verdict: approve (round 3, 2026-12-24, PR 407, head `d7ad7a95`); see "Final head" below

History: round 1, approve, its text follows; then approve in batch A (PR 437) at `aee1f63f` and `a46a1e43`. Round 2, `changes` at `60208c29`, only for a red `CI gate`.

Round 1, 2026-12-22. Base `f5ff5f3b681201018b1ea96ef9b90713f18943f9` (`origin/main`), head `8a3c60f0f97a4696f99d4dc1d0b058898b9b0386`. `CI gate` on the head: success.

Findings: none.

Checked by running, in a separate export of the head with its own database:
- `spec/services/admin_metrics_spec.rb` and `spec/requests/admin_spec.rb`: 181 examples, 0 failures. RuboCop on the three changed Ruby files: clean.
- With `admin_metrics.rb` put back to `main`: 9 of the 11 new examples fail. The other two are the member and signed-out refusals, which guard existing behaviour (disclosed in `## Dev`).
- Faults put in one at a time, each caught: 7-day boundary `>=` made `>`, smoke/official exclusion removed, "active" not limited to shared-link signups, panel not rendered.

Read, not run here: the e2e journey and the full suite (CI green), and the red e2e run (from `## Dev`; the test commit does precede the code commit).

Judgement calls:
- The hint gives a date, not the S2F-163 card id. The date is true: S2F-163 went live 2026-12-22T09:06Z (v267) and its release watch ended healthy.
- No system spec with `across_viewports`: the card names none, the markup is the existing metric grid, and the admin journey runs at desktop and mobile.

Optional:
- `spec/requests/admin_spec.rb` "shared catch signups shows zeros" stubs `catch_share_link` off, but no code reads that flag yet, so the stub has no effect today. It only guards against someone gating the panel later.

Review-only principles: 1 ok (counts only) · 2 n/a · 3 n/a (no disabled checks added) · 4 n/a · 5 n/a · 6 n/a · 7 ok · 8 n/a · 9 ok · 10 n/a (counts only, no content shown) · 11 ok (see judgement calls) · 12 ok

### Batch A (2026-12-23)
Verdict: approve, 0 findings. PR 437, head `aee1f63f0997bd8b3d34c0ad05751850f585324c`, base `27ad1470`. `CI gate` is green on that exact head.
- This card's added and removed lines are the same in the batch as on `d2d97d5c`, and every merge is exactly what git produces by itself.
- Own run in a scratch copy: the batch's changed specs (system specs left to CI) plus the caching, analytics, blog, feed and logbook specs, 980 examples, 0 failures.
- The panel sits after "Bite reports" and before the blog views, with the newer panels on `main` intact. Its hint about Do Not Track and Global Privacy Control stays true with S2F-168.
- The commit added after round 1 (`d2d97d5c`) is tests only; read here.

### Batch A catch-up (2026-12-23)
Verdict: approve, 0 findings. PR 437, head `a46a1e437d29a0fedd8daa28717efb287cad6673`, caught up with main `a290526f` (PR 438). `CI gate` is green on that exact head.
- Diff identity: same added and removed lines in every file; old `27ad1470..aee1f63f`, new `a290526f..a46a1e43`. `bin/catch-up-check` says not clean only because main also edited `config/initializers/sentry.rb`, `spec/initializers/sentry_spec.rb` and `e2e/journeys.spec.ts`, so those were read for meaning. Both merges are exactly what git produces by itself.
- Own run in a scratch copy, in four parallel parts with a database each: 1,938 examples, 0 failures (system specs and the browser journeys left to CI).
- PR 438 does not touch the admin metrics, the dashboard or how a sign-up's source is recorded.

### Alone, caught up with main (2026-12-23)
Verdict: changes. PR 407, head `60208c2939145a6e18c57333f7c14018b6bbc8bc`, main `85343cba8ccdabea311d01f12b9dcda074ef90b0`. The code has no finding; `CI gate` is red on this head (14:46:04Z).

1. `spec/lib/starter_feed/spot_seeder_spec.rb:23` (no line of this diff): `RSpec (non-system)` failed on this one example (6,429 run), "expected not to enqueue at least 1 jobs, but enqueued 1". The fault is in the test, and main has it too: the spec asserts on enqueued jobs without the `:active_job` tag that `spec/support/active_job.rb` asks for, so it also sees a job left by an earlier test. With CI's order (seed 48286) that was `spec/requests/want_to_try_spec.rb:134`. Reproduced with those files and that seed on this head and on main `85343cba` alike. Done looks like: the failed `CI` job re-run, then the gate, and `CI gate` green on `60208c29`. If the head does not change, the code needs no further review.
   - It can come back on any branch, since each run picks a random order. Lasting fix, a card of its own and not part of this PR: tag that `describe` with `:active_job`. Tried on main with the same seed: 71 examples, 0 failures.

What was checked:
- Diff identity: same added and removed lines in all 7 files; old `f5ff5f3b681201018b1ea96ef9b90713f18943f9..d2d97d5ca049d42fa34a565221fcfed4fed0e078`, new `85343cba..60208c29`. Of main's own lines the diff changes one, in `docs/app_map.yml`, where the panel list goes on.
- The conflict, in `spec/requests/admin_spec.rb`: both cards' blocks are whole, side by side. Examples add up: main's 86 and this card's 7 make 93; in `admin_metrics_spec.rb`, 96 and 5 make 101. Outside that file the merge is what git produces by itself.
- Both counts are right together on one page: 14 sign-ups, half from a shared link, half of the catches sent late, gave 7, 14, 7, 7 and 7, 50%, 7. "Catches sent late" follows bite mode; this panel sits right before the blog views.
- No N+1: `/admin` ran 42 queries with 2 anglers and 42 with 14. This panel adds 2.
- Speed, on 100,000 accounts and 150,000 catches: about 0.2 s for this panel, 0.03 s for the late-catch figures, 1.6 s for the whole page. Fine for an admin page at this size.
- Own run in a scratch copy: both admin spec files and the sign-up source spec, 214 examples, 0 failures.

### Final head (2026-12-24)
Verdict: approve, 0 findings. PR 407, head `d7ad7a95a25029b3f89938c8e7610bb8691f2154`, main `87835a6b713a9590728fcde95f47c3ad74f001c7`. `CI gate` is green on that exact head (03:43:16Z).
- Round 2's finding is settled: main now has the `:active_job` tag in `spot_seeder_spec.rb` (S2F-186, PR 447). With the order that failed before (seed 48286): 71 examples, 0 failures.
- Diff identity: same added and removed lines in all 7 files; old `85343cba8ccdabea311d01f12b9dcda074ef90b0..60208c2939145a6e18c57333f7c14018b6bbc8bc`, new `87835a6b..d7ad7a95`. Both merges since are exactly what git produces by itself. `bin/catch-up-check` says not clean only because main edited the two files below.
- `app/services/admin_metrics.rb`: main only added the reason to the class's `rubocop:disable`. This card adds no disabled check, so the new rule that each needs a reason does not touch it.
- `spec/requests/admin_spec.rb`: main reworked the Sentry test endpoint's examples (S2F-184), in another part of the file. Examples add up: main's 87 and this card's 7 make 94.
- Own run in a scratch copy: admin, Sentry test endpoint, admin metrics, sign-up source and route safety specs, 673 examples, 0 failures; RuboCop on the three changed Ruby files clean. Query count and speed not measured again: nothing they depend on changed.

## QA
Verdict: pass

Round 4, 2026-12-24, PR 407 alone, head `d7ad7a95a25029b3f89938c8e7610bb8691f2154`, caught up with main `87835a6b`. `CI gate` is success on this head. The card's added and removed lines are the same as at `60208c29`; everything below was run again on this head.
History: round 1 pass at 8a3c60f0 (one test-only commit, d2d97d5c); batch A (PR 437) pass at aee1f63f and a46a1e43; round 3 pass at 60208c29, `CI gate` red then on a test main had too, since fixed (S2F-186).

By hand on `/admin`, desktop and phone, same figures on both. Order: from shared links in 7 days / all signups in 7 days / from shared links in total / active.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. Panel with four figures, zeros when none | pass | None: 0/0/0/0. Two in the week, one of them a minute inside 7 days: 2/2/2/0. Adding one a second past 7 days, one from June, and two with no source either side of the edge: 2/3/4/0. After a catch (twice), a saved spot and a bite report by three of them: 2/3/4/3. Then a real sign-up from `/?ref=catch_share` added 1 to the first three, and one with `DNT: 1` added 1 to all signups only. The exact 7-day instant is in the unit spec |
| 2. Smoke-test and official accounts left out | pass | Smoke, house and founder accounts signed up now from a shared link, two of them with a catch: no figure moved. Unit spec passes |
| 3. Counts only; members refused | pass | No link, table, image, name, email, species or spot in the panel. Member (web and iOS user agent) sent to `/`, guest to sign-in; neither answer contains the panel. `pages.spec.ts` "admin pages are refused to a member" passes |

**With main's "Catches sent late" panel:** both right on the same page, and neither moved the other. Late tiles 0, 0%, 0, then 3, 50%, 2 (a late catch a second past 7 days, and those of the smoke and house accounts, left out). A late catch at Monday 00:00 UTC went to this week's row and one a second earlier to last week's; the rows match the database. It sits after Bite mode and this card's panel right before Blog views, as the card asks, so they are not next to each other. No sideways scroll.

**Ran:** both spec files, 195 examples, 0 failures, also at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day; `bin/e2e` (Chromium 1259) admin and Skipper journeys, the member refusal and the admin accessibility gate, 15 passed, setup included; own browser walk, 2 of 2.

**Seen in round 3, not this card:** the light-theme admin accessibility gate failed at both sizes when run without the Skipper journey, on `/admin/ai_usage` only (`#chart-2`, contrast 2.84). It passed with that journey in the run. Likely cause, not confirmed: an empty chart shows a faint "No data". This card does not touch that page.

**Not run or tested:** `bin/verify --fast` and `bin/spec-for` (the conflict-resolver ran the first on `f559c48a`, the head before); late catches sent by a real offline phone (rows were set in the database); production data. No tests added, nothing pushed. Screenshots: `/tmp/qa164b/shots/`.

## Visual
Round 3, 2026-12-24. PR 407, head `d7ad7a95`, baseline main `87835a6b`. Same scratch database and port for both. The standard suite was compared once this round, as asked.
History: round 1 (2026-12-22) pass at `d2d97d5c` against `32868fd3`; round 2 (2026-12-23) pass at `60208c29` against `85343cba`.

Verdict: pass

Pages, desktop 1280 and phone Pixel 7 412: `/`, `/discover`, `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`, three video posts and the feed's Videos tab. 26 of 28 passed; the two that differ are `/admin` at each width.

| Page | Viewport | Class | Notes |
| --- | --- | --- | --- |
| `/admin` | desktop, phone | intended | Criterion 1: "`/admin` shows a "Shared catch signups" panel". The page is 265 px (desktop) and 460 px (phone) taller. `tmp/visual/S2F-164-r3/suite-run1/visual-admin-admin-admin-{desktop,mobile}/admin-{expected,actual,diff}.png` |
| `/profiles` | desktop, phone | noise | Under the threshold. A repeat run of main differs from the baseline too |

`/admin` closely, full page, light and dark (`tmp/visual/S2F-164-r3/admin/{main,branch}-admin-full-*.png`):
- **Above the panel:** identical to main on desktop. On a phone one row of pixels differs, at the bottom edge of the box that masks the bite reports chart.
- **Below the panel:** the same sections in the same order, moved down, compared side by side.
- **Shared catch signups**, with figures and with zeros: four tiles in a row on desktop, two by two on a phone, 40 px gaps above and below. No overlap, clipping, low contrast or sideways scroll. `tmp/visual/S2F-164-r3/admin/branch-*catch-share-signups-*.png`
- **Catches sent late:** byte-identical to main.
- Charts are masked in these captures, so their contents were not compared.

Not opened: `/admin/sentry_test`, new on main. It has no page of its own (it raises an error on purpose), `/admin` does not link to it, and this card does not touch it. Also not repeated: 320 px (round 1 covered it).

## Risk
Round 4, 2026-12-24, this card alone (PR 407), head `d7ad7a95a25029b3f89938c8e7610bb8691f2154`, base `origin/main` `87835a6b713a9590728fcde95f47c3ad74f001c7`.
History: round 1 (`d2d97d5c`): auto_merge/low, 7/7, `CI gate` success; round 2 (batch A, PR 437, `a46a1e43`): auto_merge/high for the four cards, 49/49; round 3 (`60208c29`): red/low, `CI gate` failed on `spot_seeder_spec.rb:16`, a spec outside this card.

Verdict: auto_merge

- Tier low, 11 structural points: admin 5 (`admin_metrics.rb`, the new partial, `dashboard/index.html.erb`), size 6. 7 files, 267 lines.
- Changed-line coverage 100% (7/7), tier needs 80%. No conditionals changed.
- Gaps: none. Hard stops: none. No raise: the added and removed lines are the same as at `60208c29`.
- CI on the head: `CI gate` success (completed 03:43:16Z, read 03:51Z), no failed check. Round 3's failure is addressed on main by S2F-186 (PR 447, `87835a6b`).
- Local run: `admin_spec.rb`, `admin_metrics_spec.rb` and `spot_seeder_spec.rb`: 197 examples, 0 failures. The whole suite is left to CI.

## Conflicts
Verdict: resolved

Merged `main` `87835a6b` (PR 454, records PR 457, PR 447 the `spot_seeder_spec` fix) into the branch, 2026-12-24. New head `d7ad7a95`, pushed normally. No conflicts and no file changed on both sides; the card's own added and removed lines are the same before and after (7 files, 0 differ).

Checks: `spec/requests/admin_spec.rb`, `spec/services/admin_metrics_spec.rb` and `spec/lib/starter_feed/spot_seeder_spec.rb` 197 examples, 0 failures; `bin/app-map --check` OK; `bundle-audit` (advisories updated) no vulnerabilities. `bin/verify --fast`, `bin/lint` and Playwright were not re-run on this head (they passed on `f559c48a`); left to CI, as asked. `CI gate` on the new head was not read.

Catch-up: clean
- old base `d770072bc00bd579a06f0a4b8ab42c1a7b24cfb9`, old head `f559c48aa8f5aaee44d3e4f6fdb0abb5b4f5daad`, new main `87835a6b713a9590728fcde95f47c3ad74f001c7`, new head `d7ad7a95a25029b3f89938c8e7610bb8691f2154`

History: 2026-12-22 and 2026-12-23 merged into batch A (PR 437), no conflicts; 2026-12-23 onto `85343cba` (S2F-204), head `60208c29`, one conflict in `spec/requests/admin_spec.rb`, both panels kept, not clean; 2026-12-24 onto `d770072b`, head `f559c48a`, no conflicts, not clean (`app/services/admin_metrics.rb`, `spec/requests/admin_spec.rb`); 2026-12-24 onto `87835a6b` (this one), clean.

## Release
- 2026-12-24 merged: PR 407, `8b39db9287df7c398412a87786a420c6188d9db4`, 04:09:15Z.
- Heroku: v293, created **2026-12-24T04:12:52Z**. Previous and rollback target: v292, commit `87835a6b713a9590728fcde95f47c3ad74f001c7`. No migration, no flag.
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51507138626 (curl checks 26 of 26; Playwright 73 passed, including "admin pages are refused to a member").
- Sentry watch: healthy, no regression reasons, to 04:44:09Z. Foreground windows with the same `--since`: 8 min (5 checks, ended 04:21:42Z), 8 min (5, 04:29:58Z), 8 min (5, 04:38:04Z), 6 min (4, 04:44:09Z).
- Sentry test error (PR 441, merged 2026-12-23T17:37:07Z): none seen. The project shows 0 error events received in the last 24 hours and the newest listed is 2026-12-17T17:21:34Z. So it is still unproven that an error event gets through. `operations-check` check-ins are ok through 04:40Z.
- Live, read-only: `/up/ready` ok, `/up/revision` is this commit, signed-out `/admin` redirects to sign-in.
- Not checked: the two new counts on the admin dashboard (no admin sign-in here; the smoke account is a member).
- Undone: nothing.
- Status: released.
