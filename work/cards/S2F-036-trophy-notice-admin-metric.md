---
id: S2F-036
title: /admin shows how many members got a trophy-record notice in the last 7 days and how many logged a catch or spot after it
status: released
idea: I-009             # the work/ideas.md entry this came from
branch: card/S2F-036-trophy-notice-admin-metric
depends_on: [S2F-032]   # S2F-032 writes users.trophy_beaten_notified_at (column from S2F-031) when a notice is delivered
touches_schema: false   # reads an existing column; no migration
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: trophy_beaten_notice  # same flag as the notices it measures; the section and its queries are skipped when off
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-013, S2F-022, S2F-004]  # S2F-013: admin_metrics.rb + admin/dashboard/index.html.erb; S2F-022: admin_metrics.rb + admin_metrics_spec.rb; S2F-004: admin/dashboard/index.html.erb + admin_spec.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [admin, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 275
---

## Why
The strategy's "Measurable" rule asks every feature to name the number it moves and show it on `/admin`. I-009's
trophy notices (S2F-032 to S2F-035) are meant to move weekly active anglers through behaviour 2, "an angler comes
back between trips". Nothing on `/admin` shows whether they do. This card adds the smallest metric that does: how
many members were notified in the last 7 days and how many of them logged a catch or saved a spot after their
notice. The 4-week kill rule reads it too.

## Acceptance criteria

1. Given real anglers whose `trophy_beaten_notified_at` is 1, 6 and 9 days ago and one with `NULL`,
   `AdminMetrics#trophy_notice_stats['Notified (last 7 days)']` is 2.
   Verify: `spec/services/admin_metrics_spec.rb` "#trophy_notice_stats counts members notified in the last 7 days"
2. Of those notified in the last 7 days, a member who logged a catch after their `trophy_beaten_notified_at` and
   one who saved a spot after it count as came back; one whose only activity is before the notice does not.
   `['Came back after notice']` reflects that, and `['Came back %']` is came back / notified rounded to one decimal
   (0.0 when none notified).
   Verify: `spec/services/admin_metrics_spec.rb` "#trophy_notice_stats counts a catch or saved spot after the notice"
3. Smoke-test accounts and official accounts are left out of every count.
   Verify: `spec/services/admin_metrics_spec.rb` "#trophy_notice_stats leaves out smoke-test and official accounts"
4. When an admin opens `/admin` with `trophy_beaten_notice` on for them, a "Trophy notices" section shows the three
   numbers, counts only, with no names, emails or links to anglers. With the flag off, the section is absent and
   `trophy_notice_stats` is not called. A non-admin is still redirected.
   Verify: `spec/requests/admin_spec.rb` "the dashboard shows trophy notice counts only when trophy_beaten_notice is on"
5. `trophy_notice_stats` runs a fixed number of queries (at most 2) however many members were notified.
   Verify: `spec/services/admin_metrics_spec.rb` "#trophy_notice_stats runs a constant number of queries"

## Design decisions

- `AdminMetrics#trophy_notice_stats` returns an ordered hash
  `{ 'Notified (last 7 days)' => n, 'Came back after notice' => m, 'Came back %' => pct }`, in the Win-back block of
  `app/services/admin_metrics.rb`, modelled on S2F-022's `welcome_back_stats`.
- Population: `AnglerActivity.anglers` (`User.real.where(official: false)`), the same anglers every win-back metric
  counts.
- Notified = population with `trophy_beaten_notified_at >= 7.days.ago`. The column is written only when a notice is
  delivered (S2F-032's claim), so it is one row per recipient; an opted-out member never claims, so is never counted.
- Came back = notified members with an `AnglerActivity.events` row where
  `events.created_at > users.trophy_beaten_notified_at`: one `COUNT(DISTINCT users.id)` with an `EXISTS` subquery.
  No upper bound: the 7-day window already bounds it. `Came back %` via the existing `percentage_of`.
- Known approximation, documented in a comment: the column holds only the latest notice per member, so a member
  notified twice in 7 days counts once, measured from the later notice. Acceptable at this scale; no events table.
- View: a new partial `app/views/admin/dashboard/_trophy_notices.html.erb`, rendered from
  `app/views/admin/dashboard/index.html.erb` directly after the win-back section, wrapped in
  `FeatureFlag.enabled?(:trophy_beaten_notice, current_user)` so flag-off runs none of its queries. Title "Trophy
  notices"; an `admin-metric-grid` of the three values; hint "Members told another angler beat their trophy
  record, and how many logged a catch or saved a spot after the notice. Excludes test and house accounts."
- No new route, controller change or chart.
- App map: no new globs needed (`app/views/admin/**` and `app/services/admin_metrics.rb` are already in `admin`);
  update the `admin` summary to mention the trophy notice counts.
- Judge: S2F-004 (same dashboard view and `admin_spec.rb`) is on `main` but was rolled back in production (v137, fix idea I-013). Base this card on `main` as it stands after the I-013 fix lands, and render the new partial independently of the `lapsed_anglers_admin` section so either can be flagged off or reverted alone.

## Out of scope
- Email open or click tracking, push delivery counts.
- Per-member lists, drill-downs, or a series over time.
- Any change to the notice job, the cap or the column.

## Notes for the developer
- Files: `app/services/admin_metrics.rb`, `app/views/admin/dashboard/index.html.erb`,
  `app/views/admin/dashboard/_trophy_notices.html.erb` (new), `spec/services/admin_metrics_spec.rb`,
  `spec/requests/admin_spec.rb`, `docs/app_map.yml` (admin summary).
- Start after S2F-032 merges (and so S2F-031's column is on `main`). Hot files are shared with S2F-013, S2F-022 and
  S2F-004: rebase onto whichever merged first.
- Specs: set `trophy_beaten_notified_at` directly with explicit timestamps under `freeze_time`/`travel_to`; no need
  to run the job. Stub `FeatureFlag.enabled?` for the off case (unset is on in test). Count queries with
  `ActiveSupport::Notifications.subscribed` on `sql.active_record` as the other constant-query examples in
  `admin_metrics_spec.rb` do.
- Invariants: counts only (operations rule: no emails or names); `Admin::BaseController` gates auth; prosopite
  (aggregate queries only, no per-member loads).

## Log
- 2026-12-13 refiner: created (judge fix 1 on S2F-033)
- 2026-12-13 judge: approve. 5 specced criteria, counts only, at most 2 queries, population is `AnglerActivity.anglers` (origin/main) like the other win-back metrics, no migration or route, behind trophy_beaten_notice; overlaps filled.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/275 (branch `claude/s2f-036-trophy-notice-admin-metric`, head 475482d). Stacked on #274 (S2F-032) on #270; to be caught up by merging `origin/main` after those merge. Only commit 475482d is this card.
- bin/verify: cloud session, run by stage on 2026-12-13: app map check passed; `bin/rspec` excluding `spec/system` passed (4217 examples, 0 failures, 62 pending); `bin/rubocop` passed; `bin/lint` passed; brakeman passed; `yarn test` passed (292). System specs and Playwright not run here: `CI gate` is the proof. `bin/changed-lines-coverage` 7/7 lines, `bin/tests-accompany-code` ok. New specs green under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day.
- Files: `app/services/admin_metrics.rb` (`trophy_notice_stats` after the Win-back block, private `events_after_trophy_notice`), `app/views/admin/dashboard/_trophy_notices.html.erb` (new), `app/views/admin/dashboard/index.html.erb` (own flag guard right after the win-back render), `spec/services/admin_metrics_spec.rb` (new `#trophy_notice_stats` describe at the end), `spec/requests/admin_spec.rb` (new describe before "the engagement page"), `docs/app_map.yml` (admin summary).
- For the reviewer: "came back" is a correlated `EXISTS` over `AnglerActivity.events` (`user_spots.user_id = users.id AND user_spots.created_at > users.trophy_beaten_notified_at`), so it inherits the events' population filter. Window is inline `7.days.ago` (no new constant, to stay out of the constants block that S2F-022 also edits). The percentage tile renders as `33.3%`; the integer tiles via `number_with_delimiter`. The flag-off example stubs `FeatureFlag.enabled?(:trophy_beaten_notice, admin)` to false and asserts `trophy_notice_stats` is never called.

## Review
Verdict: approve

Reviewed commit 475482d only (`git diff f3eb141 475482d`; f3eb141 is an ancestor of PR 274's current head 0358f03). CI gate on 475482d: completed / success (REST check-runs).

Findings: none.

- AC1 to AC5 each have the named example in `spec/services/admin_metrics_spec.rb` / `spec/requests/admin_spec.rb`, and each would fail without the change (the method and section do not exist before it). AC2 covers the catch and saved-spot paths, activity before the notice, and a stale notice outside the window. The 0.0 case is asserted. AC3 covers smoke-test, official and founder accounts. AC4 asserts counts only (no names, emails, profile links, `a`/`table`/`li`), that flag-off renders no section and never calls `trophy_notice_stats`, and that a non-admin is redirected. AC5 asserts the query count stays the same from 2 to 22 notified members and is at most 2.
- Correctness: the population is `AnglerActivity.anglers`. "Came back" is a correlated `EXISTS` over `AnglerActivity.events` (aliased `user_spots`) with a strict `>` on the notice time. The inner `anglers.select(:id)` subselect does not shadow the outer `users` reference. `percentage_of` handles zero.
- Auth: no controller or route change, and the dashboard is still gated by `Admin::BaseController`. The flag guard is separate from `lapsed_anglers_admin`, as the judge asked.
- app_map: the admin summary is updated. The new partial is already covered by the `app/views/admin/**` glob.
- Scope: only the six files the card lists.
- Conflict with S2F-022 (PR 272, head b625729): `git merge-tree` shows textual conflicts in `app/services/admin_metrics.rb` (both add a method block in the same spot after the win-back chart method) and `docs/app_map.yml` (both extend the same admin summary sentence). Both are additive, so the resolution keeps both sides: `welcome_back_stats` plus its helpers and `trophy_notice_stats` plus `events_after_trophy_notice`, and a summary naming both sections. The two spec files merge cleanly.

Optional:
- Admin has no system specs, so there is no `across_viewports` coverage. The partial reuses the existing responsive `admin-metric-grid`, like `_winback`.

Review-only principles: 1 ok (counts only, no coordinates); 2 n/a (admin-only, not signed-out); 3 ok (no new disables); 4 n/a (no AzureService); 5 n/a (no form); 6 n/a (no feed code); 7 ok (aggregation in AdminMetrics); 8 n/a (no backfill/migration); 9 ok (tests fail without change; the only stubs are FeatureFlag/AdminMetrics.new for the off case, not the thing under test); 10 n/a (no new way to see or act on content; counts only); 11 ok (reuses responsive admin grid; admin surfaces have no system specs, noted under Optional); 12 ok (commit message, comments and spec use no real names or emails).

## QA
History: 2026-12-13 QA round 1 on 475482d, pushed test-only 2ab9671: pass.

Tested on 2ab9671 (475482d plus QA specs). Cloud session, so `bin/verify` was run stage by stage: app map check OK; `bin/rspec` excluding `spec/system` 4219 examples, 0 failures, 62 pending; `bin/rubocop` clean; `bin/lint` exit 0; brakeman 0 warnings; `yarn test` 292 passed. System specs and Playwright were not run (they can't run here). `CI gate` on 475482d: success. On 2ab9671 it was still in progress when this was written. No file in the diff is listed in `config/mutation.yml`.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Notified at 1/6/9 days and NULL gives 2 | pass | `admin_metrics_spec.rb` "#trophy_notice_stats counts members notified in the last 7 days". The window moved to 8 or 6 days, or made exclusive, survived the card's specs. QA added "#trophy_notice_stats includes a notice exactly 7 days old and not one a second older" (0d/7d-1s/8d), which fails on all three mutants. |
| 2 | Catch or saved spot after notice counts, before does not, % rounded, 0.0 when none | pass | "#trophy_notice_stats counts a catch or saved spot after the notice" (66.7, and 0/0/0.0). Dropping the EXISTS, or a wrong denominator, fails it. `>` relaxed to `>=` survived. QA added "#trophy_notice_stats does not count activity at the same instant as the notice", which kills it. |
| 3 | Smoke-test and official accounts excluded | pass | "#trophy_notice_stats leaves out smoke-test and official accounts" (smoke, official, founder). Using `User.where` in place of `AnglerActivity.anglers` fails it. |
| 4 | /admin section counts only when flag on; absent and not called when off; non-admin redirected | pass | `admin_spec.rb` "the dashboard shows trophy notice counts only when trophy_beaten_notice is on". Removing the guard or dropping the user argument fails it. Manual check on dev, PORT 3036, admin dev login, 3 dev users given notice times (restored to NULL, then `db:seed`): flag on shows 2 / 2 / 100.0%, no links, no horizontal overflow at 1280 or 390 (`/tmp/s2f036qa/on-desktop.png`, `/tmp/s2f036qa/on-mobile.png`). `FEATURE_TROPHY_BEATEN_NOTICE=off`: no section at either width (`/tmp/s2f036qa/off-*.png`). Non-admin dev login sent to `/`. |
| 5 | At most 2 queries regardless of count | pass | "#trophy_notice_stats runs a constant number of queries" (2 notified vs 22, at most 2). |

Clocks: `admin_metrics_spec.rb` and `admin_spec.rb` green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day, including the QA examples. All dated records are created under `travel_to`.

Verdict: pass

## Risk

Verdict: auto_merge
Tier: low (11 structural points: +5 admin, +6 size; 6 files, 216 lines)
Head: 2ab9671. Scored with `--base f3eb141` (branch cut before PR 274 / S2F-032 head 0358f03; the diff is only this card's 6 files). Rescore against origin/main once PR 274 merges.
Coverage: changed-line 100.0% (7/7), tier needs 80%. Full suite 97.38% lines. `yarn test:coverage` 100% lines (no JS changed).
Specs: `bin/rspec` excluding system specs green (cloud session, no Chrome); system specs covered by CI.
CI: `CI gate` completed/success on 2ab9671; all check runs success.
Hard stops: none. Admin view shows counts only (no coordinates or emails).
Gaps: 0

History: round 1 auto_merge/low.

## Privacy
- 2026-12-13 privacy-auditor at 2ab9671 (diff f3eb141..2ab9671): no findings; counts only, admin-only, no spot columns read.

## Visual
Head 2ab9671 vs baseline origin/main 093292e. Scratch DB `spot2fish_visual_s2f_036` (seeded), port 3136. Page: `/admin` as dev admin, desktop (Desktop Chrome) and mobile (Pixel 7).

- Flag off (`FEATURE_TROPHY_BEATEN_NOTICE=off`), run twice: no difference from main at either viewport (both runs pass).
- Flag on (`=on`, 3 non-admin dev users given a notice time 2 days ago), run twice with the same result: **intended**. AC4 says "a 'Trophy notices' section shows the three numbers, counts only". The only change is that section, inserted between the KPI grid and the charts. On desktop it is a title, a one-line hint and three tiles (3 / 3 / 100.0%) in the standard `admin-metric-grid`. On mobile it uses the same 2-column grid as the KPI tiles, with the third tile wrapping alone, like "Pending Reports" above it. It shows no names, emails or links. Nothing below it moved except by the section's height (+364px on mobile). Width stays at 412px, so there is no horizontal scroll, overlap or clipping. Styling matches the neighbouring admin sections. Screenshots: `/tmp/s2f036v-out/on1/results/visual-admin-admin-admin-{desktop,mobile}/admin-{expected,actual,diff}.png` (on2 is the same). Baseline: `/tmp/s2f036v-out/baseline/`.
- Noise: none.

Verdict: pass
History: 2026-12-13 round 1 at 2ab9671: pass.

## Conflicts
History: round 1 (2026-12-13, release batch B).

- Batch B chain (2026-12-13): 270 <- origin/main 15f0144; 274 <- new 270; 275 <- new 274; 280 <- new 275; 281 <- new 280. Merge commits only, no rebase, no force-push. No head changes config/mutation.yml or .github/ relative to main.
- Merge: `git merge` new S2F-032 head 4a83b9c (main 15f0144 + S2F-031 + S2F-032) into claude/s2f-036-trophy-notice-admin-metric. Conflicted: app/services/admin_metrics.rb, docs/app_map.yml. spec/requests/admin_spec.rb and spec/services/admin_metrics_spec.rb auto-merged (both sides' examples kept).
  - admin_metrics.rb: main (S2F-022) added `welcome_back_stats` (/admin/engagement Welcome-back card counts); this card added `trophy_notice_stats` at the same spot. Kept both public methods, main's first, then this card's; private helpers (`welcome_back_counts`, `events_after_trophy_notice`) both kept by git.
  - docs/app_map.yml (admin feature summary): main added the engagement page's "Welcome-back card" sentence; this card added the dashboard's "Trophy notices" section. Kept both sentences.
- Local checks: bin/app-map --check OK; bin/rubocop (changed Ruby files) 0 offenses; `bin/spec-for --no-system app/services/admin_metrics.rb docs/app_map.yml` (admin_spec, admin_metrics_spec, admin_pagination, admin_preview_emails, email_prospect, angler_activity) 96 examples, 0 failures. Chain run on the 281 head: 2324 examples, 0 failures. No bin/verify (cloud session).
- Catch-up: not clean. Old base b0ac961a82e67dca62ff109b8fc9ac65ea667738, old head 2ab9671, new main 15f014443593c20a35c70fd41a43b2640842e1d0, new head 8eafcc759fba31da4c92dedb0cff2e629dcc58aa. Merge had conflicts; main changed admin_metrics.rb, admin_spec.rb, admin_metrics_spec.rb and app_map.yml, all in the card's diff; the diff also now carries S2F-032's QA change to spec/requests/trophies_spec.rb.

Verdict: resolved
- CI gate on 8eafcc7: failure. Failed workflow: "Runtime smoke (production boot behind Puma)", stage "Sentry: a failing request behind Puma reaches the DSN": `FAILED: only events, transactions, sessions and client reports were sent (check_in, event, transaction)`. Not a listed known flake; the same workflow passed on 59eb8a3 and c1ec2f6, which contain this head unchanged, so it looks like a timing flake (a cron check_in envelope landing in the capture window). Needs a re-run before PR 275 merges.

## Review
History: earlier rounds approved the card code; this round (2026-12-13) re-reviews the batch-B catch-up merge only.

Verdict: approve
Range: old base b0ac961 / old head 2ab9671 -> new main 15f0144 / new head 8eafcc7 (merge 2ab9671 + 4a83b9c). Not a clean catch-up, so no diff-identity shortcut. Reviewed the merge resolution.
- `git merge-tree` of the two parents differs from 8eafcc7 only in the two conflicted files (app/services/admin_metrics.rb, docs/app_map.yml). Everything else, including admin_spec.rb and admin_metrics_spec.rb, matches git's automatic merge.
- admin_metrics.rb: `git diff origin/main c1ec2f6` adds only lines. Main's `welcome_back_stats` and its private helper are untouched, and the card's `trophy_notice_stats` (around line 251) and `events_after_trophy_notice` (around line 379) match the card's pre-merge version line for line. Nothing from main was dropped.
- docs/app_map.yml admin summary: main's "Welcome-back card" sentence and the card's "Trophy notices" sentence are both there. Only the line wrapping changed.
- Gate files: `git diff --name-only origin/main c1ec2f6` touches none of config/mutation.yml, .github/, script/ci/ or bin/ci-*.
- Migration 20261213110000 (S2F-031) is additive (nullable column, if_not_exists, with_lock_retries, reversible), and it is still the newest migration (main's newest is 20261213100000).
- CI: `CI gate` on 8eafcc7 is a failure (Runtime smoke, Sentry-capture stage). 59eb8a3 and c1ec2f6 contain this head unchanged and are green. Not blocking for the batch. If PR 275 merges on its own, re-run its gate first.
Findings: none.
Review-only principles: 1 ok, 2 n/a, 3 ok (no new disables), 4 n/a, 5 n/a, 6 n/a, 7 ok (aggregation stays in AdminMetrics), 8 n/a, 9 ok (the resolution kept both sides' examples), 10 n/a, 11 ok (unchanged from the approved card), 12 ok.

## Release

2026-12-13: batch B (trophy "record beaten" chain), merged with merge commits; merge sha 4610e6a; final main 78140427714df646fe4181d55cf434307ed8a8f4. Rollback target Heroku v148 (15f014443593c20a35c70fd41a43b2640842e1d0). Status: deploying.

Release verified (release-watcher): Heroku v149 (7814042) released 2026-12-13T22:11:07Z, previous v148 (15f0144); gate run 49170806122 (Post-deploy gate 7814042) success; Sentry watch healthy (ended 2026-12-13T22:43:56Z); monitor.yml no red run after release. Covers batch B. Status: released.
