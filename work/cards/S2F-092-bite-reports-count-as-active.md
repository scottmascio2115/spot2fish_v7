---
id: S2F-092
title: A bite report makes an angler active, and admins see bite reports per week
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-053
branch: card/S2F-092-bite-reports-count-as-active
depends_on: [S2F-089]   # the spot_reports table and model
touches_schema: false
ios: false
flag: spot_bite_reports # the feature's metric; the admin section and the activity definition are not flag-gated (no rows exist until members can post)
hard_stop: []
overlaps: [S2F-082, S2F-085]            # judge: both edit admin_metrics.rb and admin/dashboard/index.html.erb; app/services/admin_metrics.rb, app/services/angler_activity.rb, app/views/admin/dashboard/index.html.erb: no other proposed card touches them at refine time
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: null
---

## Why
Scott decided on 2026-12-17 (22:23Z; work/strategy.md "Active angler" and the weekly goal) that
posting a bite report on a spot counts as activity, like logging a catch or saving a spot,
effective once I-053 ships. `AnglerActivity` is the one definition the admin numbers, the
welcome-back card and the win-back email agree on, so it must include `spot_reports`. Strategy
"Guardrails, Measurable" also needs the feature's own number on /admin: bite reports per week.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. `AnglerActivity.events` includes one row per bite report (its `created_at`) for real, non-official anglers, alongside catches and spot saves, and `AnglerActivity.last_active_at(user)` takes the latest of the three.
   Verify: unit: `spec/services/angler_activity_spec.rb` "counts a bite report as an event at its created_at", "leaves out smoke-test and official anglers' bite reports", "last_active_at is the latest catch, save or bite report"
2. On /admin, an angler whose only activity in a week is a bite report counts in that week's "Active" number and in the "active (<30 days)" lapsed bucket, and the section's hint says "logged a catch, saved a spot or posted a bite report".
   Verify: unit: `spec/services/admin_metrics_spec.rb` "weekly_active_anglers counts a bite-report-only angler", "lapsed_anglers puts a recent bite reporter in the active bucket" · integration: `spec/requests/admin/dashboard_spec.rb` "the active anglers hint names bite reports"
3. The welcome-back card is not shown to an angler whose last 30 days hold only a bite report, and the win-back recap ("Your spots are waiting") is not sent to one who posted a bite report in the last 30 days; an angler whose only activity ever is a bite report is not added to its audience.
   Verify: unit: `spec/services/welcome_back_spec.rb` "a recent bite report means not lapsed"; `spec/services/winback_audience_spec.rb` "a bite report in the last 30 days keeps an angler out", "a bite report alone does not put an angler in the audience"
4. The /admin dashboard has a "Bite reports" section showing, for the last 7 days, bite reports posted, anglers who posted one, reports with an ice thickness, and reports currently under review, plus a weekly bite-reports chart over the same weeks as the active-anglers chart; counts only (no names, notes, spots or links), real non-official anglers only, shown whatever the flag stage (zeros while it is off).
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (assert the "Bite reports" heading) · integration: `spec/requests/admin/dashboard_spec.rb` "shows the Bite reports counts", "a member is refused /admin" (existing) · unit: `spec/services/admin_metrics_spec.rb` "bite_report_stats counts the last 7 days, anglers, ice and under review", "bite_reports_per_week returns every week, zero-filled"
5. Each of these is a fixed number of aggregate queries whatever the number of anglers and reports.
   Verify: unit: `spec/services/admin_metrics_spec.rb` "bite_report_stats is one query", "bite_reports_per_week is one query" · integration: `spec/requests/admin/dashboard_spec.rb` dashboard query count unchanged between 1 and 20 bite reports

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- `AnglerActivity.events`: the union gains `SpotReport` as a third arm (`[Catch, UserSpot, SpotReport]`), same `select(:user_id, :created_at)` and `user_id: anglers.select(:id)`; `last_active_at` takes `GREATEST` over the three maxima. Keep the alias trick (`UserSpot` table alias) unchanged. Update the class comment ("a catch, a saved spot or a bite report").
- `WinbackAudience.lapsed`: add only `where.not(activity(SpotReport, since: now - QUIET).exists)` (a recent bite report means not quiet); the "did something once" OR stays catches and saves, because the recap is about the angler's own spots and catches and would be empty for someone with only a bite report. Update its comment to say so. The audience can only shrink; `WinbackMailer` copy, caps and timing are unchanged.
- Judge: the narrower win-back reading is confirmed: a recent bite report only removes an angler from the audience; a bite-report-only angler is never added. Widening the audience would be a new email send (email budget, Scott), and the recap would have nothing of theirs to show.
- `WelcomeBack` reads `AnglerActivity.last_active_at`, so it changes with no code edit; update its comment and the `feed` notes in `docs/app_map.yml` ("without a catch, saved spot or bite report").
- `AdminMetrics#bite_report_stats` returns `{ reports:, anglers:, with_ice:, under_review: }` from one `SpotReport.unscoped.where(user_id: AnglerActivity.anglers.select(:id), created_at: 7.days.ago..).pick(...)` with `COUNT(*)`, `COUNT(DISTINCT user_id)`, `COUNT(*) FILTER (WHERE ice_thickness_in IS NOT NULL)` and `COUNT(*) FILTER (WHERE EXISTS pending report)`. `AdminMetrics#bite_reports_per_week(weeks: WINBACK_WEEKS)` uses `group_by_week(:created_at, last: weeks, week_start: Date.beginning_of_week).count`, same population.
- View `app/views/admin/dashboard/_bite_reports.html.erb`, rendered after `_spot_patterns` in `admin/dashboard/index.html.erb`, same `admin-section` / `admin-metric-grid` markup as `_bite_mode`, plus a Chartkick `column_chart` of `bite_reports_per_week`. Hint: "Bite reports posted on spots in the last 7 days. Excludes test and house accounts." Not flag-gated (as `_bite_mode`/`_spot_patterns`).
- The `_winback` section hint (and any admin copy that defines active as "a catch or a saved spot") changes to "logged a catch, saved a spot or posted a bite report". No member-facing copy changes.
- `docs/app_map.yml`: `admin` summary and notes name the Bite reports section and the new activity definition; new partial in its code via the existing `app/views/admin/**` glob.

## Out of scope
- Any change to how catches or saves count, to `RankingSeed`/`AnglerRanker`, or to win-back email timing or copy.
- A `docs/feature_flags.yml` edit (S2F-090 already names this section as the metric).
- Slice 2 metrics (feed item, bite mode prompt): DEFERRED with Slice 2.

## Notes for the developer
- Files: `app/services/angler_activity.rb`, `app/services/winback_audience.rb`, `app/services/welcome_back.rb` (comment only), `app/services/admin_metrics.rb`, `app/views/admin/dashboard/_bite_reports.html.erb`, `app/views/admin/dashboard/index.html.erb`, `app/views/admin/dashboard/_winback.html.erb` (hint copy), `docs/app_map.yml`, the specs named above, `e2e/journeys.spec.ts`.
- Invariants: counts only, never names/coordinates/notes on /admin (`docs/operations.md` signal rule); N+1 / fixed aggregate queries; `Admin::BaseController` gate unchanged.
- Can ship before S2F-090/S2F-091 (it reads only the table): with no rows, every number is unchanged and the section shows zeros.
- Email: the win-back audience can only shrink, so no email budget question; `winback_email` flag untouched.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1); narrower win-back reading confirmed; judge filled overlaps (S2F-082, S2F-085)

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/347 (branch `card/S2F-092-bite-reports-count-as-active`, head e6b28d6, from main f6a877d)
- Quick checks (2026-12-18): `bin/verify --fast` pass, `bin/lint` pass, `bin/tests-accompany-code --base origin/main` ok (5 behaviour files, 7 test files), `bin/changed-lines-coverage --only ruby` 19/19 lines, `bin/app-map --check` OK, touched specs green under `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day (180 examples each). No `app/javascript/` change, so no `yarn test` beyond the one `--fast` runs.
- CI gate on e6b28d6: green (2026-12-18; RSpec both legs, Playwright e2e, RuboCop, Tests accompany code, Changed JS lines all success)
- Red first (commit b53013e, before any app code):
  - `bin/rspec spec/services/angler_activity_spec.rb` "counts a bite report as an event at its created_at": `expected collection contained: [[127, 2026-12-06 12:00], [128, 2026-12-05 12:00]]` (reporter missing)
  - same file "last_active_at is the latest catch, save or bite report": `expected: 2026-12-07 12:00:00` (got the save, 8 days ago)
  - same file "leaves out smoke-test and official anglers' bite reports": green before and after (exclusion guard; there was no bite report arm to leak through)
  - `bin/rspec spec/services/admin_metrics_spec.rb` "weekly_active_anglers counts a bite-report-only angler": `expected: 2` (got 1); "lapsed_anglers puts a recent bite reporter in the active bucket": `expected: {"Active (<30 days)" => 1, "Quiet 30–59 days" => 1, ...}`
  - same file "bite_report_stats ..." (3 examples) and "bite_reports_per_week ..." (3 examples): `NoMethodError` (methods did not exist)
  - `bin/rspec spec/services/welcome_back_spec.rb` "a recent bite report means not lapsed": `expect(service.since).to eq(3.days.ago)` `expected: 2026-12-10 12:00:00` (got the 90-day-old catch)
  - `bin/rspec spec/services/winback_audience_spec.rb` "a bite report in the last 30 days keeps an angler out": `expected collection contained: [#<User id: 297 ...>]` (both anglers returned); "a bite report alone does not put an angler in the audience": green before and after (guard against widening)
  - `bin/rspec spec/requests/admin/dashboard_spec.rb` "the active anglers hint names bite reports": `expected: "Active = logged a catch, saved a spot or posted a bite report. ..."`; "shows the Bite reports counts" and "... with zeros while spot_bite_reports is off": `NoMethodError` on the missing `#bite-reports` section; "runs the same number of queries with 1 and with 20 bite reports" and "a member is refused /admin": green before and after (guards)
  - `bin/rspec spec/requests/admin_spec.rb` win-back, trophy notices and welcome-back hint assertions (updated copy): `expected ... to include "... saved a spot or posted a bite report ..."`
  - `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue" --project journeys-desktop` with the old `index.html.erb`: `Locator: locator('#bite-reports').getByRole('heading', { name: 'Bite reports', exact: true }) Error: element(s) not found`
- bin/e2e: `e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"` 2 passed (desktop + mobile). No new routes, no `pages.spec.ts` change.
- Files: `app/services/angler_activity.rb`, `app/services/winback_audience.rb`, `app/services/welcome_back.rb` (comment), `app/services/admin_metrics.rb`, `app/views/admin/dashboard/_bite_reports.html.erb` (new), `app/views/admin/dashboard/index.html.erb`, `app/views/admin/dashboard/_winback.html.erb`, `app/views/admin/dashboard/_trophy_notices.html.erb`, `app/views/admin/analytics/engagement.html.erb`, `docs/app_map.yml`, `spec/services/{angler_activity,admin_metrics,welcome_back,winback_audience}_spec.rb`, `spec/requests/admin/dashboard_spec.rb`, `spec/requests/admin_spec.rb`, `e2e/journeys.spec.ts`.
- For the reviewer:
  1. Placement: the card says "rendered after `_spot_patterns`". Main now has S2F-101's `_smart_catch_form` right after `_spot_patterns`, and `spec/requests/admin_spec.rb` pins it there (`ids.index('smart-catch-form') == ids.index('spot-patterns') + 1`), so `_bite_reports` renders after `_smart_catch_form` (still after `_spot_patterns`); the request spec asserts it comes after spot-patterns.
  2. Copy beyond `_winback`: the trophy notices hint and the /admin/engagement welcome-back card hint said "logged a catch or saved a spot", but both count `AnglerActivity.events`, which now includes bite reports, so they say "logged a catch, saved a spot or posted a bite report" (design decision "any admin copy that defines active as ..."). The win-back email card on /admin/engagement is unchanged: `WINBACK_CAME_BACK_SQL` is its own catches/saves SQL, which the card leaves alone.
  3. `WinbackAudience.lapsed`: rubocop's AbcSize failed with a third `where.not`, so the three recent-activity checks became one `where.not(active_since(...))` (an OR of the three EXISTS; NOT (a OR b OR c) is the same filter). The "did something once" OR is still catches and saves only.
  4. `AnglerActivity` now names its arms in `SOURCES = [Catch, UserSpot, SpotReport]`; the union is a left fold of `UnionAll`, the `UserSpot` table alias is unchanged. A bite report under review still counts as activity (as a reported catch does).
  5. `bite_report_stats` under_review: `COUNT(*) FILTER (WHERE EXISTS (<pending Report for this SpotReport>))`, built from `Report.pending` with `to_sql` (an Arel `exists.to_sql` kept its `$n` bind and clashed with the outer query's binds).

## Review
- History: round 1 (2026-12-18) approve at e6b28d6 (CI gate green, 0 findings); round 2 (2026-12-19) changes at ae58b8c (diff identity same, CI gate red from Runtime smoke flake I-059 only); round 3 (this one, 2026-12-19) full re-review after the catch-up onto d5ca091.

Verdict: approve

Catch-up: `bin/catch-up-check --old-base 17a63235ada9f57e6337e7d43dcc87e8b87ba5b1 --old-head ae58b8ced565a228929a08a96a90bcd45fc91413 --new-main d5ca0914c7bf3f3ec1d8445e6002d762255b4bcc --new-head 21ea7f1c0d575b8abce383271b52687a775d691e` reports not clean: there is a merge conflict, and main (S2F-082) touched admin_metrics.rb, index.html.erb, journeys.spec.ts, admin_spec.rb and admin_metrics_spec.rb. So I reviewed `git diff d5ca091 21ea7f1` in full (20 files, +582/-43) against the card.

Findings: none.

Checked:
- The hand edit is correct and in scope. `AdminMetrics#trip_forecast_stats` counts "active" as `AnglerActivity.events` with `created_at` in the last 7 days, and this card adds `SpotReport` to those events. A bite-report-only angler who was shown a forecast now counts as "Of them, active". The old hint "logged a catch or saved a spot" would therefore be false. The card's design decision says any admin copy that defines active as "a catch or a saved spot" changes to "logged a catch, saved a spot or posted a bite report". The edit is admin-only, member copy is unchanged, and it is consistent with the winback, trophy and welcome-back hints. Main's exact-match assertion (`spec/requests/admin_spec.rb:548-550`) was updated to the new text and is still an exact `eq`, so it is not loosened. The `trip_forecast_stats` comment and the app_map admin summary match the code.
- Other "catch or saved spot" texts left as they are, which is correct: `WINBACK_CAME_BACK_SQL` and the engagement win-back email hint (`engagement.html.erb:41`) are their own catches/saves SQL, and the card leaves win-back email metrics alone. `WinbackAudience`'s "did something once" stays catches/saves per the judge. Trophy notices and welcome-back conversion both read `AnglerActivity.events` (`admin_metrics.rb:525`, `WELCOME_BACK_CONVERTED_SQL` via `%<events>s`), so their new copy is true.
- Panel order in `index.html.erb:50-54` is spot_patterns, trip_forecast, smart_catch_form, bite_reports. The specs pin it: `admin_spec.rb:557,666-667` (trip-forecast = spot-patterns+1, smart-catch-form = +2), and `admin/dashboard_spec.rb:154` (bite-reports after spot-patterns). Together these put bite-reports after smart-catch-form.
- Both sides' specs and e2e are intact. In `git diff d5ca091 21ea7f1 -- spec/ e2e/` the only removed lines are the four admin hint assertions, each replaced by a stricter one naming bite reports. The trophy one went from "Excludes test and house accounts." to the full sentence. S2F-082's trip forecast journey (`e2e/journeys.spec.ts:584`), its admin assertions and `spec/services/trip_forecast_spec.rb` are untouched. This card's `#bite-reports` e2e assertions sit after the smart catch form ones.
- `docs/app_map.yml` keeps S2F-082's trip forecast entries and notes, plus this card's Bite reports panel note ("after the smart catch form panel") and the activity definition. The app map check is green in CI.
- Code otherwise matches round 1: `AnglerActivity::SOURCES`, `WinbackAudience.active_since` (can only shrink), and `bite_report_stats`/`bite_reports_per_week` as one aggregate query each, counts only, `AnglerActivity.anglers` only. There is no authorization change: still `Admin::BaseController`, and the member refusal is specced.
- Locally on 21ea7f1 (`TEST_DATABASE_NAME=spot2fish_test_s2f092_review`, db:prepare with main's new migration): the card's specs plus `trip_forecast_spec`, `admin_spec`, `feed_welcome_back_spec` and `winback_email_job_spec` give 255 examples, 0 failures.
- CI gate on 21ea7f1 is completed/success. All applicable checks are success, including Runtime smoke, RSpec non-system and system, Playwright e2e, RuboCop, Brakeman, Tests accompany code and Changed JS lines. The "Already passed on its pull request?" checks are skipped by design. No `.github/`, `script/ci/` or `bin/ci-*` change.
- TDD history: the branch history is unchanged from round 1 (red-first commit b53013e before the app code). The merge commit adds only the conflict resolution and the hint edit with its assertion.

Optional (non-blocking):
- `app/services/admin_metrics.rb:46` (welcome-back SQL comment) and `:523` (trophy events comment) still say "a catch or saved spot" although both read `AnglerActivity.events`. The comment lines at `:231-232`, `:289` and `:331-333` are not re-wrapped.
- No spec shows a bite-report-only angler counting as "Of them, active" in the trip forecast panel. It follows from `AnglerActivity.events`, which is specced, but a one-example guard in `admin_metrics_spec` would pin the new hint's claim.

Review-only principles: 1 ok (counts only, no coordinates/names/notes, specced) · 2 n/a (admin-only) · 3 ok (no new disables) · 4 n/a · 5 n/a · 6 n/a · 7 ok (all aggregation in AdminMetrics) · 8 n/a · 9 ok (assertions are exact, none loosened) · 10 ok (no new way to see or act on content; counts only) · 11 ok (Playwright journey on desktop and mobile) · 12 ok

## QA
- History: round 1 (this one), 2026-12-18, head e6b28d6 -> cb47543 (QA tests only).

Tested PR 347 in /home/user/wt/S2F-092 (test DB `spot2fish_test_s2f092_qa`, private dev DB `spot2fish_s2f092_qa_dev`, server on :3092). Flag note: the card's `spot_bite_reports` flag does not gate any of this card's code; the dev spec stubs it off and the section shows zeros.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | `AnglerActivity.events` has bite reports (real non-official anglers), `last_active_at` takes the latest of three | pass | `spec/services/angler_activity_spec.rb` 3 named examples green; QA added "counts a bite report under review (QA)" (fails on main) |
| 2 | /admin Active and "active (<30 days)" count a bite-report-only angler; hint names bite reports | pass | `spec/services/admin_metrics_spec.rb` 2 named examples + `spec/requests/admin/dashboard_spec.rb` "the active anglers hint names bite reports" green; QA added "weekly_active_anglers counts an angler with a catch and a bite report once (QA)" (guard, green on main too); live: Active (<30 days) went 21 -> 22 after QA Friend's bite report; hint seen at 1280 and 390 px (`/home/user/wt/S2F-092/tmp/qa-s2f092/winback-{desktop,phone}.png`) |
| 3 | No welcome-back card with only a bite report in the last 30 days; no win-back recap; bite-report-only angler never in the audience | pass | named `welcome_back_spec` / `winback_audience_spec` examples green; QA added `spec/requests/feed_welcome_back_spec.rb` "bite reports (QA S2F-092)" (GET /feed: no card when the only recent activity is a bite report under review, which fails on main; card still shown for a bite report older than 30 days) and `spec/jobs/winback_email_job_spec.rb` "bite reports (QA S2F-092)" (flag on: recent and under-review reporters are not sent, a 45-day-old report is sent, a bite-report-only angler is not; fails on main); live runner on the dev DB: audience = only the plain lapsed angler; welcome-back eligibility false for a recent reporter |
| 4 | "Bite reports" section: 7-day counts, anglers, ice, under review, weekly chart on the same weeks; counts only; real anglers; any flag stage | pass | dev request + unit specs green; QA added "bite_report_stats counts a twice-reported bite report once (QA)" (fails on main: no method); `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"` 2 passed (desktop + mobile); live /admin as QA Admin shows 2 / 2 / 1 / 1 (a 9-day-old report is left out of the tiles and shown in the previous week's bar), 12 weeks; no note, spot name, angler names or links in the section; no horizontal overflow at 390 px (`/home/user/wt/S2F-092/tmp/qa-s2f092/bite-reports-{desktop,phone}.png`); a member is sent to / and a signed-out visitor to sign-in |
| 5 | Fixed number of aggregate queries | pass | "bite_report_stats is one query", "bite_reports_per_week is one query", dashboard 1-vs-20 query count green; a 1-to-20 change would fail them |

Other checks:
- Proven against main app files (`git checkout origin/main -- app/services/{admin_metrics,angler_activity,winback_audience}.rb app/views/admin/dashboard/index.html.erb`): 4 of 6 QA examples fail; the 30-day boundary feed example and the distinct-angler example are guards and pass on both.
- SPEC_CLOCK utc-midnight, month-end, year-end, leap-day: the card's specs plus `winback_email_job_spec` and `feed_welcome_back_spec` give 214 examples, 0 failures for each value. Every new example freezes the clock.
- Mutation in my head: flip the QUIET bound, drop the SpotReport arm, use JOIN instead of EXISTS for under review, or drop the anglers filter, and a named example fails for each. `config/mutation.yml` lists no file this card touches.
- PR checks on e6b28d6: `CI gate`, `Tests accompany code` and `Changed JS lines` green; `bin/changed-lines-coverage --only ruby` 19/19.
- Ran: `bin/verify --fast` pass; `bin/spec-for --no-system <card files>` 2542 examples, 0 failures. The full `bin/spec-for` ran `spec/system`, which fails locally on every example because ChromeDriver does not match the installed Chrome (an environment problem). CI's RSpec runs them and is green on e6b28d6.
- Pushed test-only commit cb47543 (4 spec files). Re-score risk on the new head.

Verdict: pass

## Risk
- History: round 1 auto_merge/medium at cb47543; catch-ups onto main 17a6323 (ae58b8c, S2F-090) and d5ca091 (21ea7f1, S2F-082, hand edit of the admin Trip forecast hint wording); this is round 2.

Verdict: auto_merge

- Tier medium; 25 structural points (+5 admin: `app/services/admin_metrics.rb`, `app/views/admin/analytics/engagement.html.erb`, `app/views/admin/dashboard/_bite_reports.html.erb`; +20 size, 20 files, 625 lines). No hard stops. Script exit 0.
- Changed-line coverage 100.0% (19/19), tier needs 90%.
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome) at 21ea7f1: 5306 examples, 0 failures, 63 pending (Azurite not reachable, environment only). System specs rely on CI.
- CI gate on 21ea7f1: completed / success.
- Sanity check (raise only): the hint wording edit is text only (admin view, spec assertion updated). No new route, public page, coordinates or email send. No gaps.
- Gaps: none (0).

## Release
- 2026-12-19 merged PR 347, merge commit 96d0ab759b44b83e5b7252419ef73fbe09c17a4f (head 21ea7f1). Previous release: v228, commit d5ca0914c7bf3f3ec1d8445e6002d762255b4bcc. Waiting for release-watcher.
- Release (release-watcher, 2026-12-19): Heroku v230 (commit 96d0ab7, live 07:27:00Z), previous v229 (d5ca091; the merge note said v228, Heroku reports v229). Gate run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50459848319: success. Sentry watch 07:27Z to 07:59:50Z (32.8 min, windows 8/8/8/5 min, 5/5/5/4 checks): healthy, no new issues. monitor.yml latest run (2026-12-18) is before the release. No rollback, no flag change, no fix idea.
Status: released
