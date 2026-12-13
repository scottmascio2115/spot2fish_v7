---
id: S2F-013
title: Admins can preview the win-back email and see how many recipients came back
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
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
