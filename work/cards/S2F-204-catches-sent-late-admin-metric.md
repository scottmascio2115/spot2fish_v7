---
id: S2F-204
title: Admins see how many catches were sent late each week
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null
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
