---
id: S2F-164
title: Admins see how many signups came from shared catch links
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/high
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
Verdict: approve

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

## QA
Verdict: pass

Round 1, 2026-12-22. App code tested: `8a3c60f0` (`CI gate` green, all checks listed there success). QA pushed one test-only commit, `d2d97d5c`: that is the new head, so risk needs re-scoring and `CI gate` must go green on it.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. Panel with four figures, zeros when none | pass | Named unit and request specs pass; they pin the 7-day edge (exactly 7 days in, one second more out), all three activity types and one angler with several events. New request spec "shared catch signups counts a real signup from a shared link, active once it logs a catch". Browser: panel read 0/23/0/0, then 1/24/1/0 after signing up at `/users/sign_up?ref=catch_share`; 24 matches the database. Screenshots `/tmp/qa164/desktop.png`, `/tmp/qa164/mobile.png` (390 px, no sideways scroll). e2e journey: green in CI, not rerun by QA. |
| 2. Smoke-test and official accounts left out | pass | Unit "catch_share_signup_stats leaves out smoke and official accounts": smoke, official and founder accounts, each with a catch, a spot and a bite report, change none of the four figures. |
| 3. Counts only; members refused | pass | Request "shared catch signups shows counts only" and the member and signed-out refusals pass. Browser: member sent to `/` with no panel, signed out sent to sign-in. e2e "admin pages are refused to a member": green in CI, not rerun by QA. |

- Ran: both spec files (181 examples, 0 failures) with no `SPEC_CLOCK` and with utc-midnight, month-end, year-end and leap-day, before the new spec was added; the 7 "shared catch signups" request examples, new one included, with the same four clocks; `bin/verify --fast` with the new spec (2434 examples, 0 failures, 63 pending; those seen in the output need Azurite). `bin/spec-for` was used with `--list` only: `bin/verify --fast` runs the mapped specs.
- Test strength, checked by reading: a changed boundary, source word, exclusion or activity source would fail a named example. The diff touches no file in `config/mutation.yml`, so no mutation run applies.
- No flag on this card. Block and invalid-input paths do not apply: the panel takes no input and shows no angler.
- Findings: none.

QA history: round 1 pass (2026-12-22).

### Batch A
Verdict: pass (round 2, 2026-12-23), PR 437 at `a46a1e43`, caught up with main `a290526f` (PR 438). The batch's own added and removed lines are the same as at `aee1f63f`. No tests added, nothing pushed; `CI gate` green on this head.
History: round 1 pass at `aee1f63f`.
Ran: the four cards' spec files plus PR 438's personal-best, catches, feed and env-number specs (701 examples, 0 failures; again at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day), 35 Playwright tests, and the round 1 browser walk again with a new personal-best check (14 of 14, desktop and phone). `bin/verify --fast` not re-run on this head. Browser here: Chromium build 1243, older than the 1259 Playwright now asks for.
- With S2F-168, first time together: over 11 sign-ups per screen size the shared-link figures rose by 1 for each sign-up from a shared link without the signal and by 0 for each with it. All signups rose by 1 every time, as designed. A new public catch for one counted account raised "active" by 1 (that catch was added in the database, not through the form).
- Panel fits a phone; a member sees no panel.
- Not tested: production data.

## Visual
Round 1, 2026-12-22. Baseline `origin/main` `32868fd3`, branch `d2d97d5c`, same scratch database. Compared twice, same result both times. The branch is one release behind main (S2F-166, a hidden field on the catch form, nothing visible).

Verdict: pass

Pages, desktop 1280 and phone Pixel 7 412: `/`, `/discover`, `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`. 18 of 20 passed; the two that differ are `/admin` at each width.

| Page | Viewport | Class | Notes |
| --- | --- | --- | --- |
| `/admin` | desktop, phone | intended | Criterion 1: "`/admin` shows a "Shared catch signups" panel". It sits between Bite reports and Blog views and makes the page 266 px (desktop) and 460 px (phone) taller. Everything above it is pixel-identical. Everything below is the same content moved down (compared side by side; some lines land 1 px higher or lower, because the panel's height is not a whole number of pixels). `tmp/visual/S2F-164/run1/visual-admin-admin-admin-{desktop,mobile}/admin-{expected,actual,diff}.png` |

- Also looked at with non-zero figures, light and dark, at 1280, 412 and 320 px: `tmp/visual/S2F-164/branch/panel-*.png`. Tiles: four in a row on desktop, two by two on a phone, one column at 320 px. 40 px gaps above and below, like its neighbours; no overlap, clipping or low contrast; no sideways scroll at 1280 or 412.
- Seen, not caused by this card: at 320 px `/admin` is 12 px wider than the screen. Main measures the same.

## Risk
Batch A, 2026-12-23: PR 437 (S2F-168, 171, 172, 164, one release), head `a46a1e437d29a0fedd8daa28717efb287cad6673`, base `origin/main` `a290526f4d5aea611892acc0489a2beea1106052`. One score for the whole diff. History: card branch round 1 (`d2d97d5c`, PR 407): auto_merge/low, 7/7, `CI gate` success.

Verdict: auto_merge

- Tier high, 95 structural points: auth 20 (`concerns/signup_ref.rb`), schema 15, config 15 (`content_security_policy.rb`, `sentry.rb`), feed 10, routes 5, admin 5, size 25. 54 files, 1,685 lines.
- Changed-line coverage 100% (49/49), tier needs 95%. Branch arms 18/18.
- Gaps: none. Hard stops: none. No raise (app, config, migration and flag diff read).
- CI on the head: `CI gate` success (25 check runs succeeded, the gate included; none failed).
- Local run: a subset (the batch's non-system specs, `spec/routing`, `user`, `feed` and `catches` specs): 1,754 examples, 0 failures. The whole suite, system specs included, is left to CI.
- This card in the batch: admin-only counts, no schema change.

## Conflicts
Verdict: resolved

Merged `main` `85343cba` (S2F-204 / PR 445, among others) into the branch, 2026-12-23. New head `60208c29`, pushed normally. One text conflict; the card's own added and removed lines are the same before and after (7 files, 0 differ).

- `spec/requests/admin_spec.rb` (the conflict): S2F-164 and S2F-204 each added a `describe` for their own dashboard panel at the same place. Kept both whole, side by side: main's file as is, with this card's 127 lines after the "catches sent late" block.
- `app/services/admin_metrics.rb` (merged by git, read): S2F-204 adds the late-catch counts, this card the shared-link signup counts. Separate constants and methods; both kept.
- `app/views/admin/dashboard/index.html.erb` (merged by git, read): "Catches sent late" stays right after bite mode, "Shared catch signups" right before blog views. Specs for both positions pass.
- `docs/app_map.yml`, `e2e/journeys.spec.ts`, `spec/services/admin_metrics_spec.rb` (merged by git, read): both sides' entries and checks kept.

Checks: `spec/requests/admin_spec.rb` and `spec/services/admin_metrics_spec.rb` 194 examples, 0 failures; `bin/app-map --check` OK; `bin/verify --fast` passed (2,709 examples, 0 failures, 63 pending because Azurite is not running here); `bin/lint` passed; Playwright admin and Skipper journeys plus the admin accessibility gate 14 passed (desktop and phone, local Chromium 1243, not CI's 1259). `CI gate` on the new head was not read.

Catch-up: not clean
- old base `f5ff5f3b681201018b1ea96ef9b90713f18943f9`, old head `d2d97d5ca049d42fa34a565221fcfed4fed0e078`, new main `85343cba8ccdabea311d01f12b9dcda074ef90b0`, new head `60208c2939145a6e18c57333f7c14018b6bbc8bc`
- merging the old head with the new main conflicts
- main changed `app/services/admin_metrics.rb`, `app/views/admin/dashboard/index.html.erb`, `e2e/journeys.spec.ts`, `spec/requests/admin_spec.rb` and `spec/services/admin_metrics_spec.rb`, which the card's diff touches
- the card's diff of `app/services/admin_metrics.rb`, `app/views/admin/dashboard/index.html.erb`, `e2e/journeys.spec.ts` and `spec/requests/admin_spec.rb` differs after the catch-up
- registry `docs/app_map.yml` changed on both sides: allowed

History: 2026-12-22 and 2026-12-23 merged into batch A (PR 437), no conflicts; 2026-12-23 this branch's own first catch-up, onto `85343cba` (resolved).
