---
id: S2F-014
title: Emails to a member carry a signed one-click unsubscribe link and a List-Unsubscribe header
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-007             # the work/ideas.md entry this came from
branch: card/S2F-014-unsubscribe-links-in-emails
depends_on: [S2F-010]   # needs the /unsubscribe route, the token and EmailPreferences
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: signed_unsubscribe # switches the existing single-member emails from the /email_enroll footer to the signed link + headers
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-010, S2F-012]     # S2F-010: builds URLs from its route; S2F-012: WinbackMailer calls the helper added here and renders the shared footer
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 263
---

## Why
Split from S2F-010 (judge fix 1). The signed `/unsubscribe` page exists after S2F-010, but every email still links
to `/email_enroll`, where anyone can type any address, and none sets `List-Unsubscribe`, which mail providers
increasingly expect for bulk mail (deliverability, a named risk of I-007). This card adds the shared mailer helper
that sets the signed link and headers, uses it in the existing single-member emails behind `signed_unsubscribe`,
and makes it the helper the win-back email (S2F-012) and later typed emails call.

## Acceptance criteria

1. With `signed_unsubscribe` on for the recipient, the welcome, AI, first-follower, new-comment, feature
   announcement, content-under-review and avatar-removed emails each have a footer "Unsubscribe" link to
   `<mailer_site_url>/unsubscribe?token=<that member's token>` (no `type`) plus headers
   `List-Unsubscribe: <that URL>` and `List-Unsubscribe-Post: List-Unsubscribe=One-Click`; the token in the link
   resolves to the recipient (`User.find_by_token_for(:unsubscribe, ...)`).
   Verify: `spec/mailers/unsubscribe_headers_spec.rb` "each single-member mailer carries the signed link and both headers"
2. With `signed_unsubscribe` off for the recipient, those emails are unchanged: the footer links to
   `/email_enroll` and no `List-Unsubscribe` header is set.
   Verify: `spec/mailers/unsubscribe_headers_spec.rb` "flag off keeps the old footer and no header"
3. A typed call, `unsubscribable(user, type: :winback)`, sets the link (with `&type=winback`) and both headers
   whether `signed_unsubscribe` is on or off, so a typed email is never sent without its one-click opt-out; an
   unknown type raises `ArgumentError`.
   Verify: `spec/mailers/unsubscribe_headers_spec.rb` "a typed email always carries its typed link and headers" and "rejects unknown types"
4. The old typed-address form at `/email_enroll` and `POST /email` keep working exactly as before.
   Verify: `spec/requests/unsubscribe_spec.rb` (existing examples, unchanged, still green)

## Design decisions

- `ApplicationMailer#unsubscribable(user, type: nil)`:
  - `type: nil`: when `FeatureFlag.enabled?(:signed_unsubscribe, user)`, sets `@unsubscribe_url` and the two
    headers; otherwise does nothing.
  - typed (`type` in `EmailPreferences::TYPES`): always sets them, with `type` in the URL (criterion 3). The
    `signed_unsubscribe` flag is only the switch for the legacy all-email footers.
  - URL: `unsubscribe_url(token: user.generate_token_for(:unsubscribe), type:)` with host/protocol from
    `Rails.configuration.x.mailer_site_url`, as the footer builds its link today. Token in the query string only
    (S2F-010 design decision).
- Each listed mailer calls `unsubscribable(user)` before `mail`. The footer partial
  (`app/views/layouts/_email_footer.html.erb`) uses `@unsubscribe_url` when set, else the existing `/email_enroll`
  link.
- Mailers in scope: `WelcomeEmailer`, `AiMailer`, `EngagementMailer` (both), `FeatureAnnouncementMailer`,
  `ReportMailer`, `PhotoModerationMailer`. All pass no type (they unsubscribe from all).
- Flag `signed_unsubscribe`: unset in production means off (`lib/feature_flag.rb`), so production keeps the old
  footer until Scott sets it. No agent sets it to anything but `off`.
- App map: add the new spec to the `email_broadcasts` feature specs; update its summary: "emails carry a signed
  one-click unsubscribe link and List-Unsubscribe header (flag signed_unsubscribe)".

## Out of scope
- The `/unsubscribe` page itself and the token (S2F-010).
- `TripSummaryMailer` (one message to several members) and `IosAnnouncementMailer` (addressed by email, may go to
  prospects): they keep the old footer.
- Devise mails (confirmation, reset, account-change notices): transactional, no unsubscribe.
- Removing `/email_enroll` / `POST /email` (a later contract card).

## DEFERRED (needs Scott)
- Turning the signed footer on for existing emails: Scott sets `FEATURE_SIGNED_UNSUBSCRIBE` (`admins`, then `on`).
  The loop, the releaser and the release-watcher may only set it `off`.

## Notes for the developer
- Files: `app/mailers/application_mailer.rb` and the seven mailers above, `app/views/layouts/_email_footer.html.erb`,
  `spec/mailers/unsubscribe_headers_spec.rb`, `docs/app_map.yml`.
- Specs: `FeatureFlag` counts unset flags as on in test; stub `FeatureFlag.enabled?(:signed_unsubscribe, ...)`
  (or pass an env) for the flag-off case.
- Invariants: no email, token or user id in logs or Sentry; no change to what each email says besides the footer.

## Log
- 2026-12-12 refiner: created (split from S2F-010, judge fix 1: old criteria 3, 4, 9; added the typed-call criterion so the win-back email always carries its opt-out)
- 2026-12-12 judge: approve (round 2, new card from the S2F-010 split). 4 criteria with specs; legacy footers switch only behind signed_unsubscribe, set by Scott; typed emails always carry their opt-out.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/263 (head 17cf4894ae4d8f244b8299924a76817daf3c05c7), assigned to scottmascio2115.
- bin/verify: not run as one command (system specs cannot start Chrome in this environment). Ran by hand on 2026-12-13: non-system RSpec 4158 examples, 0 failures; bin/rubocop, bin/lint, brakeman (0 warnings), yarn test (292 passed), bin/app-map --check, bin/tests-accompany-code, bin/test-hygiene all clean. System specs and Playwright were left to CI. CI gate on 17cf489: success.
- Files: app/mailers/application_mailer.rb (`unsubscribable`, `signed_unsubscribe_url`, `email_type!`, all private); welcome_emailer, ai_mailer, engagement_mailer (both actions), feature_announcement_mailer, report_mailer, photo_moderation_mailer (each calls `unsubscribable(recipient)` before `mail`); app/views/layouts/_email_footer.html.erb; spec/mailers/unsubscribe_headers_spec.rb (new); the 6 existing mailer specs; e2e/journeys.spec.ts; e2e/support/backdoor/commands.rb (comment only); docs/app_map.yml (spec, summary, notes).
- Criteria: 1 and 2 are covered by spec/mailers/unsubscribe_headers_spec.rb, plus an extra example showing the flag is asked about the recipient. 3: "a typed email always carries its typed link and headers" and "rejects unknown types", using a stand-in typed mailer. 4: spec/requests/unsubscribe_spec.rb is unchanged and green.
- For the reviewer:
  - In test, flags count as on. So the 7 existing "includes an unsubscribe link/footer" mailer examples, which asserted /email_enroll, would have failed. Each one now stubs signed_unsubscribe off and keeps the same assertion. Each also has a new flag-on example that asserts the signed link and the One-Click header. No assertion was removed.
  - The e2e journey "unsubscribe: ..." also runs with flags on. It now follows the signed link from the first-follower mail while signed out and clicks Unsubscribe. The typed /email_enroll form (upper-case and padded address, unknown address) is still tested, using a third seeded angler.
  - The URL takes host, port and scheme from `mailer_site_url`, so the default port is left out (https://www.spot2fish.com/unsubscribe?token=...).
  - TripSummaryMailer and IosAnnouncementMailer are unchanged: they never set @unsubscribe_url, so they keep the old footer.
