---
id: S2F-204
title: Admins see how many catches were sent late each week
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-036             # the work/ideas.md entry this came from
branch: card/S2F-204-catches-sent-late-admin-metric
depends_on: [S2F-200]
touches_schema: false   # reads catches.sent_late, added by S2F-200
ios: false
flag: none              # admin-only counts, shown at every flag stage; this is the metric for offline_catch_queue
hard_stop: []
overlaps: [S2F-164, S2F-183, S2F-201, S2F-202, S2F-203]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 445
---

## Why
Every feature needs one number an admin can read (work/strategy.md, "Measurable"). For I-036 that is catches sent late: fish that would have been lost without the queue. The 4-week review of `offline_catch_queue` reads it next to weekly active anglers.

## Acceptance criteria
1. `/admin` shows a "Catches sent late" panel with, for the last 7 days: catches sent late, their share of all catches, and how many anglers sent one. It counts only catches marked `sent_late` and leaves out test and house accounts.
   Verify: e2e: e2e/journeys.spec.ts "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading visible) · integration: spec/requests/admin_spec.rb "dashboard shows the catches sent late panel" · unit: spec/services/admin_metrics_spec.rb "late_catch_stats counts marked catches over 7 days, excluding test and house accounts"
2. A table shows the last 12 weeks, newest first: catches sent late, all catches and weekly active anglers. A week with none shows zeros.
   Verify: integration: spec/requests/admin_spec.rb "catches sent late panel lists 12 weeks, newest first" · unit: spec/services/admin_metrics_spec.rb "late_catches_per_week fills empty weeks with zeros"
3. Bite-mode catches sent late still count in the Bite mode panel, and the queries don't grow with the number of catches.
   Verify: unit: spec/services/admin_metrics_spec.rb "a late bite-mode catch counts in both panels", "late catch figures use a fixed number of queries"
4. The panel shows counts only, with no angler, spot, species or place, and members are still refused `/admin`.
   Verify: e2e: e2e/pages.spec.ts "admin pages are refused to a member" (existing) · integration: spec/requests/admin_spec.rb "catches sent late panel shows counts only"

## Design decisions
- "Late" means `catches.sent_late`, set by the server in S2F-200 when a catch arrived on a retry or was tapped with no signal. Never work it out from `created_at` and `caught_at`: anglers log old catches by hand.
- A catch saved on its first attempt whose reply was lost is not late: it was already in the logbook.
- Weeks go by `created_at` (when it arrived), with `weekly_active_anglers`' week start and `WINBACK_WEEKS`.
- `late_catch_stats` returns `{ late:, all_catches:, late_pct:, late_anglers: }` from one aggregate query, with the population used by `bite_mode_counts`. `late_pct` is a whole percent, 0 with no catches. `late_catches_per_week` returns `{ week start Date => { late:, all_catches: } }` from two grouped queries; the view joins it with `weekly_active_anglers`.
- New partial `app/views/admin/dashboard/_late_catches.html.erb`, section id `late-catches`, with `_personal_bests.html.erb`'s markup, including the focusable scroll wrapper on the table. Render it directly after `bite_mode`, away from the line PR 437 adds. Don't check the flag.
- No new index: the range on `created_at` is the one the other panels use.

## Out of scope
- Counting catches still on phones or ones that couldn't be sent: the server never sees them.
- Charts, per-angler figures, and any edit to `docs/feature_flags.yml`.

## Notes for the developer
- Files: `app/services/admin_metrics.rb`, `app/views/admin/dashboard/index.html.erb`, the new partial, `docs/app_map.yml`, `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `e2e/journeys.spec.ts`.
- PRs 437 and 407 (S2F-164) add another panel in the same files. PRs 420 and 441 (S2F-183) edit `admin_metrics.rb`.
- Build dated records under `travel_to`. The admin journey checks that `/admin` doesn't scroll sideways on a phone.
- This can be released any time after S2F-200; it shows zeros until the flag is on.

## Log
- 2026-12-23 refiner: created
- 2026-12-23 judge: approve (overlaps filled in: S2F-201, S2F-202 and S2F-203 also edit e2e/journeys.spec.ts)

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/445 · head `fd712a752678bc8099275ec05c1909d3fa8a7c52` (base a428f581)

Checks (2026-12-23): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code`, `bin/app-map --check` pass; `bin/changed-lines-coverage --only ruby` 9 of 9 lines, 2 of 2 arms. The admin specs (194 examples) pass with the normal clock and with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day. `CI gate`: green on the head (RSpec, Playwright e2e, lint, Brakeman and smoke all ran).

Red first:
- `bin/rspec spec/services/admin_metrics_spec.rb` "late_catch_stats counts marked catches over 7 days, ...": undefined method 'late_catch_stats' for an instance of AdminMetrics
- same file, "late_catch_stats is all zeros with no catches, and 0% when none was late": undefined method 'late_catch_stats'
- same file, "goes by the sent_late mark and the arrival time, never by an old caught_at": undefined method 'late_catch_stats'
- same file, "late_catches_per_week fills empty weeks with zeros": undefined method 'late_catches_per_week'
- same file, "a late bite-mode catch counts in both panels": undefined method 'late_catch_stats'
- same file, "late catch figures use a fixed number of queries": undefined method 'late_catch_stats'
- `bin/rspec spec/requests/admin_spec.rb` "dashboard shows the catches sent late panel": undefined method 'at_css' for nil (no `#late-catches`)
- same file, "catches sent late panel shows counts only": undefined method 'css' for nil
- same file, "catches sent late panel lists 12 weeks, newest first", "puts the weekly table in a scroll box the keyboard can reach" and "shows the panel, all zeros, with offline_catch_queue off": failed in the same run. The 12-weeks example also had a mistake of mine (a `:user_spot` factory that does not exist), so its first failure was not a clean red; fixed in the code commit.
- same file, "dashboard shows the what works here panel" (order updated): undefined method '+' for nil
- `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard"`: locator('#late-catches') heading 'Catches sent late' element(s) not found, desktop and mobile
- "refuses the dashboard, catches sent late included, to a member and a visitor" was green from the start (the refusal already existed).

`bin/e2e` after: the admin journey passes on desktop and mobile (it checks sideways scroll at 360, 390 and 412px); `e2e/pages.spec.ts` "admin pages are refused to a member" passes.

Files: `app/services/admin_metrics.rb`, `app/views/admin/dashboard/_late_catches.html.erb` (new), `index.html.erb`, `_winback.html.erb` (comment only), `docs/app_map.yml`, `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `e2e/journeys.spec.ts`.

For the reviewer:
1. Two existing examples in `admin_spec.rb` changed because the card requires it. "dashboard shows the what works here panel": it now follows `late-catches`, which follows `bite-mode`. "the win-back section is hidden when lapsed_anglers_admin is off": it required that `weekly_active_anglers` never run with that flag off, but this card's unflagged table reads it. It now requires exactly one call, and still none of the other three win-back methods.
2. With `lapsed_anglers_admin` on, `weekly_active_anglers` runs twice per dashboard load (win-back chart and this table): one extra grouped query, whatever the data size.
3. The figures reuse the private `personal_bests_catches` (same population as `bite_mode_counts`) instead of adding a third copy. Not renamed, to avoid conflicts with PRs 437, 407, 420 and 441.
4. Not from this card: in this cloud session the accessibility gate "admin pages ... (light theme)" fails on `/admin/ai_usage` (`#chart-2` contrast 2.84). It fails the same way on origin/main a428f581 here, and passes in CI.

## Review
Verdict: approve

Round 1, 2026-12-23. Range `a428f581..fd712a752678bc8099275ec05c1909d3fa8a7c52`. `CI gate`: success on the head sha (RSpec both legs, Playwright e2e, RuboCop, lint, Brakeman, Tests accompany code).

Findings: none blocking.

What was checked:
- Criteria 1 to 4: each is implemented and has the tests the card names. `spec/services/admin_metrics_spec.rb` and `spec/requests/admin_spec.rb` run by me: 182 examples, 0 failures on the head; on the tests-only commit 55de4218 the same files give 12 failures, all from this card (11 new examples and the updated order example). The member and visitor refusal example was already green, as `## Dev` says. I did not run Playwright myself; that rests on CI.
- Edited example "dashboard shows the what works here panel": not weaker. It still pins an exact position, now `bite-mode`, `late-catches`, `spot-patterns`, each directly after the one before. The card asks for this order.
- Edited example "the win-back section is hidden when lapsed_anglers_admin is off": one assertion is relaxed, only as far as the card requires (an unflagged table that shows `weekly_active_anglers`). That method goes from "never" to exactly once. The other win-back methods must still never run, and the section and its text must still be absent. If the win-back section ran with the flag off, `winback_series` would trip the example.
- No test deleted or skipped, no coverage skip, no new lint disable, no new route, param, host, env var or migration. `docs/app_map.yml` describes the change correctly.

Optional:
1. `## Dev` has no `Red first:` line for the edited win-back example; it was changed in the code commit (58710fc0), not the test commit. It adapts an old expectation, so it is not a new rule that arrived without a test.
2. `## Dev` reports 194 admin examples; the two spec files named there have 182. Name the other files that were run.
3. With `lapsed_anglers_admin` on, `weekly_active_anglers` runs twice per dashboard load. It is a fixed cost; memoizing it can wait for a later card.

Review-only principles: 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 ok, 8 n/a, 9 ok (the refusal example is a guard that was already green), 10 n/a (admin aggregate counts only), 11 ok (same scroll wrapper as Personal bests; the admin journey runs on desktop and mobile and checks sideways scroll; no new system spec), 12 ok

## QA
Round 1, 2026-12-23. Head `fd712a752678bc8099275ec05c1909d3fa8a7c52`. No commits from QA: no gap found that needed a new spec.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. Panel: late catches, share, anglers, last 7 days, only `sent_late`, no test or house accounts | pass | "late_catch_stats counts marked catches over 7 days, excluding test and house accounts", "goes by the sent_late mark and the arrival time, never by an old caught_at", "dashboard shows the catches sent late panel"; admin journey (desktop, mobile). Running app with 3 late of 65 catches by 2 anglers: panel read 3, 5%, 2. The account exclusion rests on the specs; the seeded app has no house account. |
| 2. 12 weeks, newest first, zeros for empty weeks | pass | "catches sent late panel lists 12 weeks, newest first", "late_catches_per_week fills empty weeks with zeros". Running app: 12 rows from December 21 to October 05, a late catch of 3 weeks ago in the November 30 row, zeros elsewhere. |
| 3. Bite-mode late catch in both panels, fixed number of queries | pass | "a late bite-mode catch counts in both panels", "late catch figures use a fixed number of queries" (1 and 2). Running app data: one late bite-mode catch counted in both figures. |
| 4. Counts only, members refused | pass | "catches sent late panel shows counts only", "refuses the dashboard, catches sent late included, to a member and a visitor", e2e "admin pages are refused to a member". Running app: visitor sent to sign in, qa-angler sent to `/`, no panel. |

- Specs: the two admin spec files, 182 examples, 0 failures, with the normal clock and with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day.
- Would the tests notice a bug: 14 faults made by hand in a scratch copy (7-day window at 6 and 8 days, `caught_at` for `created_at`, account exclusion removed, mark inverted or dropped, distinct dropped, rounding, row order, active anglers and angler tile), each failed at least one example. `admin_metrics.rb` is not in `config/mutation.yml`.
- `bin/e2e --no-build`: the admin journey (desktop, mobile) and the member refusal pass, 5 of 5 with sign-in setup. This session lacks the browser build Playwright expects, so the installed 1243 build was used.
- `bin/verify --fast`: pass (2695 examples, 0 failures, 63 pending). `bin/spec-for --no-system` over the changed `app/` files: 227 examples, 0 failures.
- CI on this head: `CI gate`, `Tests accompany code`, `RSpec` (runs the changed-lines gate) and `Playwright e2e` green. No mutation check ran.
- Flag: none on the card. "shows the panel, all zeros, with offline_catch_queue off" passes.
- Phone (390px): the page does not scroll sideways; the weekly table scrolls in its own box, with the last column partly cut until scrolled, as designed.
- Screenshots (temporary, this session only): `/tmp/s2f204-shots/desktop.png`, `/tmp/s2f204-shots/mobile.png`.

Verdict: pass

## Visual
Verdict: pass

Round 1, 2026-12-23. Head `fd712a752678bc8099275ec05c1909d3fa8a7c52` against main `a428f581`, same database and port, comparison run twice with the same result. Seeded data plus 90 scratch catches over 12 weeks, 33 of them marked sent late.

Covered:
- Desktop (1280px) and Pixel 7 (412px): `/`, `/discover`, `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`. 18 of 20 screenshots match main.
- `/admin` also at 768px and 360px, the panel in light and dark theme, and the panel at 360px with nothing sent late.

Differences:
- `/admin` desktop: **intended**. The page is 923px taller, all from the new panel after Bite mode (criterion 1, "`/admin` shows a "Catches sent late" panel"; criterion 2, "A table shows the last 12 weeks, newest first"). `/tmp/s2f204/results2/visual-admin-admin-admin-desktop/admin-{expected,actual,diff}.png`
- `/admin` mobile: **intended**, same panel, 1405px taller. `/tmp/s2f204/results2/visual-admin-admin-admin-mobile/admin-{expected,actual,diff}.png`
- With the panel cut out, the rest of `/admin` lines up with main within 1px; the small leftovers are scattered along text and card edges: **noise** (sub-pixel rounding from the shift).

Panel on its own (`/tmp/s2f204/late-{light,dark}-{1280,768,412,360}.png`, `zero-360.png`):
- Cards, headings, hints and table match Personal bests in both themes. No overlap or lost styling. The nav bar across some panel shots is the sticky header caught by the element screenshot.
- No sideways page scroll at 412px or 360px. The table scrolls inside its own box (360px of content in 346px and 294px) and shows a focus ring.
- With nothing sent late it shows 0, 0%, 0 and 12 rows.

Optional: on a 360px phone "Weekly active anglers" starts off screen or cut off, with no hint that the table scrolls. Personal bests does the same, so it is not a regression.

Not from this card: at 768px `/admin` scrolls sideways because of the top nav links (content 1148px wide). Main measures the same.

Screenshots are in this session's `/tmp` and go away with it.

## Risk
Verdict: auto_merge

Round 1, 2026-12-23. Head `fd712a752678bc8099275ec05c1909d3fa8a7c52` against main `a428f581`.

- Tier: medium, 32 structural points, 8 files, 332 lines. Factors: admin 5, raw_coordinates 15, size 12. The raw_coordinates hit is a false positive (`week.to_fs(:long)` in `_late_catches.html.erb` matches `long`; the diff renders no coordinates). It is left as scored.
- Changed-line coverage: 100% (9 of 9), tier needs 90%. The request spec and UI test the tier asks for are there (`spec/requests/admin_spec.rb`, `e2e/journeys.spec.ts`).
- Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`, 6408 examples, 0 failures, 63 pending (includes Azurite storage specs with no local Azurite). System specs and Playwright were not run here; they rest on CI.
- CI: `CI gate` success on the head; no failed check (RSpec system and non-system, Playwright e2e, storage and Redis specs, lint, Brakeman, gitleaks all green).
- Gaps: none.
- Hard stops: none.

## Release
2026-12-23. Before the merge: live is Heroku v284, commit a428f581ff10d94a1732c5f203a20c28b4373772 (rollback target).
2026-12-23. PR 445 squash-merged (head fd712a752678bc8099275ec05c1909d3fa8a7c52) as c956b1258473bdf54125d442b7134049f6603584. Handed to the release-watcher.
2026-12-23. Release watch.
- Heroku: released, v285 (c956b125), live 2026-12-23T12:32:36Z. Previous v284 (a428f581). No migration, no flag.
- Post-deploy gate: success, first attempt, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51333148388
- Sentry (since 12:32:36Z): healthy, no reasons. Windows: 9 min (6 checks, to 12:43:59Z), 8 min (5 checks, to 12:52:17Z), 8 min (5 checks, to 13:00:28Z), 3 min (3 checks, to 13:04:34Z). 30 minutes covered.
- Production monitor: latest run 2026-12-22T18:14Z, success, before this release.
- Config releases during the watch: none seen (v285 still current at 13:04Z).
- Undone: nothing. Fix idea: none.
Status: released
