---
id: S2F-013
title: Admins can preview the win-back email and see how many recipients came back
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-007             # the work/ideas.md entry this came from
branch: card/S2F-013-winback-admin-preview-metric
depends_on: [S2F-012]   # the S2F-012 half that holds WinbackMailer (the preview needs only the mailer, not the job S2F-015)
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: winback_email     # admin-visible button and card; with Scott's `admins` setting he sees the preview before real sends
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-002, S2F-022, S2F-004]     # S2F-002: dashboard view, admin_metrics.rb, engagement view; S2F-022: admin_metrics.rb, engagement view
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [admin, test, check]
attempts: { review: 0, qa: 0, tests: 1, conflicts: 0, refine: 1 }
risk: auto_merge/medium
pr: 278
---

## Why
The strategy asks every feature card to name the number it moves and make it visible on `/admin`. The win-back
email (S2F-012) should move weekly active anglers; Scott needs to see, before and after he turns real sends on,
what the email looks like and whether recipients come back. This is also the evidence for the 4-week kill review
of the `winback_email` flag.

## Acceptance criteria

1. On `/admin`, the email utilities row has a "Send win-back email" button that delivers `WinbackMailer.recap` for
   the signed-in admin to their own address (the same pattern as "Send welcome email"), regardless of whether the
   admin is in the win-back audience and without touching their `winback_email_sent_at`.
   Verify: `spec/requests/admin_preview_emails_spec.rb` "sends the win-back preview to the admin only and leaves winback_email_sent_at alone"
2. `/admin/engagement` shows a "Win-back email (last 30 days)" card with three numbers: sent (members whose
   `winback_email_sent_at` is in the last 30 days), came back (of those, members with a catch created or a spot
   saved after their `winback_email_sent_at`), and the came-back percentage (0% when none sent).
   Verify: `spec/services/admin_metrics_spec.rb` "winback_stats counts sends and returns in the window" and `spec/requests/admin_spec.rb` "engagement page shows the win-back card"
3. The metric is computed in a fixed number of queries, whatever the number of recipients (no per-member query).
   Verify: `spec/services/admin_metrics_spec.rb` "winback_stats runs a constant number of queries" (and prosopite stays quiet in `spec/requests/admin_spec.rb`)
4. Non-admins get the existing admin refusal for both the button's endpoint and the engagement page.
   Verify: `spec/requests/admin_preview_emails_spec.rb` "a non-admin cannot trigger the win-back preview" and `spec/requests/admin_spec.rb` "redirects a non-admin away from the engagement page" (add each if not already present)
5. With `winback_email` off for the signed-in admin, `/admin` has no "Send win-back email" button, a POST to the
   preview endpoint with `winback` delivers no email, `/admin/engagement` has no win-back card, and
   `AdminMetrics#winback_stats` is not called.
   Verify: `spec/requests/admin_preview_emails_spec.rb` "with winback_email off there is no win-back button and the preview sends nothing" and `spec/requests/admin_spec.rb` "with winback_email off the engagement page has no win-back card and does not compute it"

## Design decisions

- Flag: `winback_email`, checked with `FeatureFlag.enabled?(:winback_email, current_user)` in three places: the
  button in the dashboard view, the `params[:winback]` branch of `preview_email_for` (off: the branch is skipped,
  so it returns nil and nothing is delivered, as for an unknown param today), and the engagement view, which calls
  `@metrics.winback_stats` only inside the flag check (no controller-side precompute). Production: unset means off;
  only Scott sets `FEATURE_WINBACK_EMAIL` (`admins` first lets him preview before real sends), agents only `off`.
- Preview: add a `params[:winback]` branch to `Admin::DashboardController#preview_email_for` returning
  `WinbackMailer.recap(user_id)`, and a `button_to 'Send win-back email'` next to the others in
  `app/views/admin/dashboard/index.html.erb`. No new route.
- The preview for an admin with an empty logbook renders the empty-section version (S2F-012 criterion 2); that is
  fine and expected.
- Metric: `AdminMetrics#winback_stats` returning `{ sent:, came_back:, pct: }`, using the existing
  `percentage_of` helper; "came back" is one SQL query with `EXISTS` subqueries against `catches.created_at` and
  `user_spots.created_at` compared to `users.winback_email_sent_at`. Window: 30 days, fixed (not the page's
  `days` selector).
- Display: a plain KPI card in the engagement view's existing card style; no chart.
- No member names, emails or ids on the card: counts only.

## Out of scope
- Per-recipient lists, open/click tracking, tracking pixels or UTM parameters.
- Turning real sends on (Scott, see S2F-015 DEFERRED).
- The daily job (S2F-015): this card does not depend on it.

## Notes for the developer
- Files: `app/controllers/admin/dashboard_controller.rb`, `app/views/admin/dashboard/index.html.erb`,
  `app/services/admin_metrics.rb`, `app/controllers/admin/analytics_controller.rb` (engagement action),
  `app/views/admin/analytics/engagement.html.erb`, specs above.
- All aggregations live in `AdminMetrics` (admin skill). N+1: prosopite raises in request specs.
- Hot files shared with S2F-002 and S2F-022 (`admin_metrics.rb`, `admin/dashboard/index.html.erb`,
  `admin/analytics/engagement.html.erb`): rebase onto whichever merged first; keep each section behind its own flag.
- Test env counts unset flags as on: stub `FeatureFlag.enabled?(:winback_email, ...)` to false for criterion 5.

## Log
- 2026-12-12 refiner: created
- 2026-12-12 judge: revise. Fixes:
  1. `flag: none` is for invisible health work; this adds a button and a card admins see. Use `flag: winback_email` (consistent with S2F-002 and S2F-022 gating admin sections) and add a criterion with a spec that with the flag off the button, its endpoint branch and the engagement card are absent and their queries do not run. With Scott's `admins` setting he sees the preview before real sends.
  2. Fill `overlaps`: S2F-002 (dashboard view, `admin_metrics.rb`, engagement view) and S2F-022 (`admin_metrics.rb`, engagement view).
  3. Update `depends_on` to the S2F-012 split card that holds `WinbackMailer` (the preview needs only the mailer, not the job).
- 2026-12-12 refiner: revised. Fix 1: flag winback_email, criterion 5 (flag off: no button, no send, no card, no query). Fix 2: overlaps S2F-002, S2F-022. Fix 3: depends_on S2F-012 (which kept WinbackMailer; the job is S2F-015).
- 2026-12-12 judge: approve (round 2). flag winback_email with a flag-off criterion; depends_on S2F-012 (mailer). Overlaps: added S2F-004, which now holds the dashboard and engagement view edits from the S2F-002 split.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/278 (branch `claude/s2f-013-winback-admin-preview`, head 47400c9; the orchestrator named the branch, not the card's `card/S2F-013-...`). Stacked on #277 (S2F-012, head 4a6f74a), itself on #263: catch up by merging `origin/main` after those merge, never rebase.
- bin/verify: 2026-12-13, cloud session. `bin/verify` ran and stopped at rspec: 4520 examples, 281 failures, all `spec/system/*` with "headless browser did not start" (ChromeDriver only supports Chrome 147); every non-system spec passed. Run by hand, all passed: `bin/rubocop` (696 files, no offenses), `bin/lint`, `bundle exec brakeman -q --no-pager`, `yarn test`, `bin/app-map --check`, `bin/changed-lines-coverage --only ruby` (100% lines and branch arms vs origin/main and vs #277), `bin/tests-accompany-code`. New and touched specs pass under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day. `CI gate` is the proof for system specs and Playwright. No file of mine is in `config/mutation.yml`.
- Files: `app/controllers/admin/dashboard_controller.rb`, `app/services/admin_metrics.rb`, `app/views/admin/dashboard/index.html.erb`, `app/views/admin/analytics/engagement.html.erb`, `docs/app_map.yml`, `spec/requests/admin_preview_emails_spec.rb`, `spec/requests/admin_spec.rb`, `spec/services/admin_metrics_spec.rb`. `analytics_controller.rb` is unchanged (no controller-side precompute, per the design).
- Criteria: 1 preview_emails "sends the win-back preview to the admin only and leaves winback_email_sent_at alone"; 2 admin_metrics "winback_stats counts sends and returns in the window" + admin_spec "engagement page shows the win-back card"; 3 admin_metrics "winback_stats runs a constant number of queries" (exactly 1 query at 3 and 30 recipients); 4 preview_emails "a non-admin cannot trigger the win-back preview" + admin_spec "redirects a non-admin away from the engagement page"; 5 preview_emails "with winback_email off there is no win-back button and the preview sends nothing" + admin_spec "with winback_email off the engagement page has no win-back card and does not compute it" (flag off via ENV `FEATURE_WINBACK_EMAIL=off`, so the real FeatureFlag path runs). Extra: `admins` setting shows the button/card to the admin.
- For the reviewer:
  1. The win-back preview uses `deliver_later` (orchestrator constraint; the recap runs queries); the four older previews keep `deliver_now`. Criterion 1's "same pattern" is the same button/endpoint/recipient; the spec asserts it is enqueued, not delivered in the request, and then delivered to the admin only.
  2. `preview_email_for` had to grow a fifth branch past rubocop's method length, so it is now a `PREVIEWS` table (param -> lambda on the admin user) with the same order and recipients; the iOS preview now uses `current_user` instead of re-finding the same user. Existing preview specs cover all four older branches unchanged.
  3. `winback_stats` counts `User.real` (smoke-test accounts out, like every people count in AdminMetrics); official accounts are kept since WinbackAudience keeps the founder. "After" is strict (`>`), the window start is inclusive (`>= 30.days.ago`); both boundaries are in the spec.
  4. The PR body ends with the required session line, but GitHub shows an extra `_Generated by Claude Code_` footer after it that the session's tooling appends on every write (re-set once, it came back); I left it.

## Review
History: round 1 (this one).

Verdict: approve

Range reviewed: 4a6f74a..47400c9 (stacked on #277; only S2F-013's commit). `CI gate` on 47400c9: completed / success (all 29 check runs green, read through the REST API). Touched spec files rerun locally: 83 examples, 0 failures.

Findings: none blocking.

Checked:
- AC1: `winback` branch enqueues `WinbackMailer.recap(current_user.id)` with `deliver_later`. The spec asserts it is enqueued with `admin.id`, nothing is delivered during the request, and after jobs run exactly one mail goes to the admin with no cc or bcc. Neither the admin's nor a bystander's `winback_email_sent_at` changes, and an earlier value stays the same. Neither the controller nor the mailer writes the column.
- AC2/AC3: `winback_stats` is one `pick` with `COUNT(*) FILTER (WHERE EXISTS ... OR EXISTS ...)` over `User.real`. The window start is inclusive and "after" is strict, and the spec covers both boundaries plus smoke-test, never-sent and fixed-window cases. The spec asserts 1 query at both 3 and 30 recipients. The card shows counts only, and the spec asserts no names, emails, links or lists.
- AC4: non-admin POST enqueues nothing and redirects to root, and non-admin engagement redirects (Admin::BaseController gating unchanged).
- AC5: the flag gates the dashboard button, the `preview_email_for` branch (returns nil, so nothing is enqueued), the engagement card, and the `winback_stats` call, which sits inside the view's flag check. Specs use the real FeatureFlag path via ENV `off` and `admins`.
- PREVIEWS refactor: a Ruby hash keeps insertion order, so `keys.find { params[key] }` picks the first present param exactly like the old elsif chain (same truthiness, since `params[key]` is used in both). The recipient is the signed-in admin for every entry. The four older previews still use `deliver_now`, and the unchanged per-param spec still asserts immediate delivery, so it would catch a regression. iOS: `current_user` against `User.find(current_user.id)` is the same row, with the same email and name. Equivalent.
- app_map: admin summary/notes and the WinbackMailer notes are updated truthfully, and no new files.
- Overlaps (expected merge conflicts, no logic clash): S2F-022 (`admin_metrics.rb`, `engagement.html.erb`, `admin_spec.rb`, `admin_metrics_spec.rb`, `app_map.yml`), S2F-036 (`admin_metrics.rb`, `dashboard/index.html.erb`, `admin_spec.rb`, `admin_metrics_spec.rb`, `app_map.yml`), S2F-004 (`dashboard/index.html.erb`, `engagement.html.erb`, `admin_spec.rb`, `app_map.yml`). Whichever merges second keeps each section behind its own flag.

Optional:
- `dashboard_controller.rb` `send_welcome_email`: the delivery mode keys off `params[:winback]`, not the preview chosen. A POST carrying both `welcome_email` and `winback` would `deliver_later` the welcome mail. This is harmless (admin only, same recipient), but deciding from `name == :winback` would be tighter.
- The engagement card's inline `style="margin-top: 0.75rem;"` copies the existing hint on that page. A class would be cleaner.

Review-only principles: 1 ok (counts only, no coordinates; the recap mailer is S2F-012's and already reviewed) · 2 n/a (admin-only) · 3 ok (no new disables) · 4 n/a · 5 n/a (button_to outside a turbo-frame, redirect as before) · 6 n/a · 7 ok (aggregation in AdminMetrics#winback_stats; the view only calls it) · 8 n/a · 9 ok (flag-off, boundary and query-count specs fail without the change; the AdminMetrics.new stub only spies, the flag check under test is real) · 10 n/a (no new way to see or act on member content; aggregate counts only) · 11 n/a (one button and a KPI card in the existing admin grid; no new system spec) · 12 ok

## QA
History: round 1 (this one), 2026-12-13, on 47400c9 -> pushed test-only 86a78f6.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | /admin "Send win-back email" sends `WinbackMailer.recap` to the signed-in admin only, `winback_email_sent_at` untouched | pass | `spec/requests/admin_preview_emails_spec.rb` "sends the win-back preview to the admin only and leaves winback_email_sent_at alone" + "keeps an admin's earlier winback_email_sent_at unchanged". Mutants killed: recipient switched to another member, column written in the preview. Manual (PORT 3013, `FEATURE_WINBACK_EMAIL=admins`, mail forced to `:file` in /tmp only): qa-admin clicks the button -> "Email sent to your account." snackbar (same as welcome), one MailDeliveryJob, mail file only for qa-admin@spot2fish.test, subject "Your spots are waiting", no `UPDATE users SET winback_email_sent_at` in the log. /tmp/qa013/shots/admins-admin-mobile.png, admins-winback-sent-desktop.png |
| 2 | /admin/engagement "Win-back email (last 30 days)" card: sent, came back, pct (0% when none) | pass | `spec/services/admin_metrics_spec.rb` "winback_stats counts sends and returns in the window" (+ zero-sent, fixed-window) and `spec/requests/admin_spec.rb` "engagement page shows the win-back card" (+ "shows 0% ..."). Mutants killed: window start exclusive, 31-day window, page `days` window, catch `>`->`>=`, spot EXISTS dropped, smoke accounts counted, pct inverted. **Survivor found:** spot `user_spots.created_at >`->`>=` (only the catch side had a same-instant example). QA added "winback_stats counts a spot saved after the send, not one saved at the same instant" (86a78f6), which kills it (and `<`). Manual: card renders at 1280 and 390 px, three tiles stack on mobile, no horizontal overflow (scrollWidth 375). /tmp/qa013/shots/admins-engagement-desktop.png, admins-engagement-card-mobile.png |
| 3 | Fixed number of queries | pass | `spec/services/admin_metrics_spec.rb` "winback_stats runs a constant number of queries" (1 query at 3 and 30). Per-member rewrite mutant fails that spec, and prosopite fails "engagement page shows the win-back card". Dev log: single `COUNT(*) FILTER (WHERE EXISTS ...)` pluck |
| 4 | Non-admins refused for the endpoint and the engagement page | pass | `admin_preview_emails_spec.rb` "a non-admin cannot trigger the win-back preview", `admin_spec.rb` "redirects a non-admin away from the engagement page". Gate mutant (`authorize_admin!` lets any member in) fails both. Manual: qa-angler forged POST with `winback` -> "Filter chain halted as :authorize_admin!", redirect to /, no mail. /admin/engagement -> / |
| 5 | Flag off: no button, POST sends nothing, no card, `winback_stats` not called | pass | `admin_preview_emails_spec.rb` "with winback_email off there is no win-back button and the preview sends nothing", `admin_spec.rb` "with winback_email off the engagement page has no win-back card and does not compute it". Mutants killed separately: controller flag check removed, dashboard button flag removed, engagement flag removed, `winback_stats` hoisted above the flag check. Manual (`FEATURE_WINBACK_EMAIL=off`): no button at 1280/390 (other four kept), forged admin POST with `winback` redirects to /admin, 0 new mails, no WinbackMailer or winback query in the log, no card at either width. /tmp/qa013/shots/off-admin-1280.png, off-engagement-390.png |

Clock: the three card spec files (84 examples with the new one) pass at default, `SPEC_CLOCK=utc-midnight`, `month-end`, `year-end`, `leap-day`. Every dated record is created under `travel_to(2026-12-09 12:00)`.
Unhappy paths: signed out covered by the existing "sends nothing for a guest". Blocked user n/a (admin-only). `:app` variant n/a (no `+app` admin templates). Empty/invalid input: unknown param sends nothing (existing spec).
Gates (cloud session; `bin/verify` cannot start Chrome: ChromeDriver supports only Chrome 147 and the driver host is blocked by the proxy). Run by hand on 86a78f6, all green: `bin/app-map --check`, `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (4240 examples, 0 failures, 62 pending), `bin/rubocop` (696 files, no offenses), `bin/lint`, `bundle exec brakeman -q --no-pager` (0 warnings), `yarn test` (292 passed), `bin/tests-accompany-code` (vs main and vs #277). System specs not run locally; CI `RSpec (system)` green. CI on 86a78f6: `CI gate` success (incl. changed-lines coverage in `RSpec`, `Tests accompany code`, mutation 1-4/4). No touched file is in `config/mutation.yml`.
Dev data restored with `bin/rails db:seed`. No real email sent: dev has no delivery method, so a QA-only RUBYOPT preload forced `:file` delivery to /tmp/qa013/mails in the local server process.
Non-blocking: the reviewer's note stands (`send_welcome_email` picks deliver_later from `params[:winback]`, not from the chosen preview), harmless.

Verdict: pass

## Risk

Verdict: more_tests
Tier: medium (17 structural points: +5 admin, +12 size; 8 files, 352 lines). Scored with `--base 4a6f74a` (S2F-012 cut point, stacked branch), head 86a78f6.
Specs: `bin/rspec` minus system specs (no Chrome in a cloud session): 4240 examples, 0 failures; `CI gate` green on head (system specs rely on it). Vitest coverage 100%.
Changed-line coverage: 100.0% (16/16); medium tier needs 90%.
Hard stops: none.

Gaps:
1. `app/controllers/admin/dashboard_controller.rb` (script `missing_request_spec`): the script wants a request spec at `spec/requests/admin/dashboard_spec.rb`. Dashboard actions are already exercised in `spec/requests/admin_spec.rb` and `spec/requests/admin_preview_emails_spec.rb`, so this is likely a naming-convention gap: move or add the dashboard request examples (non-admin 403/redirect, preview, came-back card) into `spec/requests/admin/dashboard_spec.rb`, or have the script accept the existing location. Do not lower the verdict by prose.

History: round 1: more_tests/medium.

## Visual
History: round 1 (this one), 2026-12-13, 86a78f6 vs origin/main bc60ecd.

Setup: own worktree `/home/user/wt/S2F-013-visual`, scratch DB `spot2fish_visual_s2f_013` (db:prepare + db:seed on main, db:migrate on the branch), port 3113, assets built for each side. Default `e2e-visual/visual.spec.ts` list plus a scratch admin spec for `/admin/engagement` (the default `VISUAL_PATHS` hook signs in as an angler, so it cannot reach admin pages). Nothing was clicked, so no mail was sent.
Pages: guest `/`, `/discover`; angler `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`; admin `/admin`, `/admin/engagement`. Viewports: desktop (Desktop Chrome 1280) and mobile (Pixel 7, 412). There were four comparison runs: `FEATURE_WINBACK_EMAIL=off` twice and `=admins` twice.

- Flag off, both runs: 22/22 match main. No differences.
- Flag admins: both runs gave the same 4 diffs, pixel-identical between runs, and the other 18 pages matched main.
  - `/admin` desktop + mobile: **intended** (criterion 1, "the email utilities row has a 'Send win-back email' button"). A fifth tonal `m3-btn` sits under "Send iOS app announcement" in the Tools card. It has the same pill, colour and type as its siblings, and the page is 40 px taller. On mobile it stacks inside the card with no clipping, and the page is 412 px wide, so it has no horizontal scroll.
  - `/admin/engagement` desktop + mobile: **intended** (criterion 2, "'Win-back email (last 30 days)' card with three numbers"). A new section between "Recent sign-ins" and "Interactions per Day" has three `admin-metric` tiles (Sent 0, Came back 0, Came back % 0.0%) and a hint line. It uses the same tile style, title and spacing as the sign-ins section. On mobile the tiles wrap 2+1 like the sign-ins tiles, and nothing overlaps or overflows.
  - Screenshots: `tmp/visual/S2F-013/results-on1/{e2e-visual-visual-admin-admin-admin-desktop,e2e-visual-visual-admin-admin-admin-mobile,tmp-vr013-admin_extra-admin-extra-admin-admin-engagement-desktop,tmp-vr013-admin_extra-admin-extra-admin-admin-engagement-mobile}/*-{expected,actual,diff}.png` (scratch worktree, removed after review).
- Noise: none. Charts and maps are masked.
- Observation (not breakage): with none sent, the percentage reads "0.0%", not the "0%" written in criterion 2. It matches the existing "0.0% of 1,000/day cap" KPI on `/admin`.

Verdict: pass

## Privacy
- 2026-12-13 privacy-auditor at 86a78f6 (diff 4a6f74a..86a78f6): no findings; preview goes only to current_user, counts only.

## Tests
History: round 1 (this one), 2026-12-13, head e425731 (merge of S2F-012 privacy fix df21f96 at 2b8d7a0, then tests).

Gaps closed: 1/1. Gap 1 (`missing_request_spec`, `app/controllers/admin/dashboard_controller.rb`) is closed by the new `spec/requests/admin/dashboard_spec.rb` (7 examples, frozen clock `travel_to 2026-12-09 12:00`), mapped under the admin feature in `docs/app_map.yml`. It covers:
- Win-back preview as admin: exactly one `WinbackMailer.recap(admin.id)` enqueued, nothing delivered inside the request, one mail to the admin after the jobs run, the admin's earlier `winback_email_sent_at` unchanged, a member's still nil.
- With `FEATURE_WINBACK_EMAIL=off`, nothing is enqueued or delivered.
- A non-admin gets a redirect to root and no recap.
- welcome_email / ai_email / announcement / ios_announcement are each still delivered inline to the admin, with no job enqueued.

Proven to fail without the change (controller temporarily changed, then restored with `git checkout HEAD`):
- Controller at base 4a6f74a: the win-back example fails.
- Flag guard removed: the flag-off example fails.
- Win-back sent with deliver_now: the win-back example fails.
- Every preview sent with deliver_later: all 4 existing-preview examples fail.
- Controller stamps `winback_email_sent_at`: both win-back examples fail.

The non-admin example guards `Admin::BaseController`, which this PR does not change, so it could not be proven by revert.

Runs:
- New and touched specs (dashboard, admin_preview_emails, admin, winback_recap/audience/mailer, admin_metrics), 141 examples, green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.
- Non-system `bin/rspec`: 4251 examples, 0 failures (62 pending).
- `bin/rubocop` clean, and `bin/app-map --check` passes.

Bugs found: none.
Risk: `bin/risk-score --base 4a6f74a` -> `Risk: auto_merge (tier medium, 17 structural points, 13 files, 506 lines)`, changed-line coverage 100.0% (17/17).

## Conflicts

- 2026-12-13 release batch C catch-up: merged the new S2F-012 head (402458a, already contains origin/main 7814042) into claude/s2f-013-winback-admin-preview.
  - `app/services/admin_metrics.rb`: this side added WINBACK_EMAIL_WINDOW/WINBACK_CAME_BACK_SQL and `winback_stats`; main added WELCOME_BACK_CONVERTED_SQL, `welcome_back_stats` and `trophy_notice_stats`. Kept all constants and all three methods.
  - `app/views/admin/analytics/engagement.html.erb`: this side's "Win-back email (last 30 days)" section (winback_email flag) and main's "Welcome-back card" section (welcome_back flag); kept both, win-back first.
  - `docs/app_map.yml` (admin summary): main's trophy-notices and welcome-back sentences, then this side's winback_email preview/card sentence.
  - No gate files differ from main. Local: bin/app-map --check OK; rubocop on 12 changed Ruby files clean; bin/spec-for --no-system on the conflicted files (7 spec files incl. admin_metrics_spec, admin_spec, dashboard_spec, admin_preview_emails_spec) 118 examples, 0 failures. CI gate on ee8a6da: success.
  - Verdict: resolved
  - Catch-up: not clean (three conflicted files). Old base b0ac961, old head e425731, new main 7814042, new head ee8a6da.

## Release

2026-12-13: batch C, PR 278 merged (merge commit) as f1c377eab1a52643b1a5615d1c5d9274016c6066; rollback target Heroku v149 (7814042). Win-back email stays off: no FEATURE_WINBACK_EMAIL set.

Release verified (release-watcher, batch C: S2F-012, 013, 015): Heroku v150 (3d58a08) released 2026-12-13T23:03:57Z, previous v149 (7814042); gate run 49176388122 (Post-deploy gate 3d58a08) success; Sentry watch healthy (three 10-minute chunks ending 23:14:43Z, 23:35:41Z, 23:46:56Z; the chunk started at 23:15 hit my own 590s shell timeout and was re-run); monitor.yml no red run after release. FEATURE_WINBACK_EMAIL unset, no flag changes. Status: released.
