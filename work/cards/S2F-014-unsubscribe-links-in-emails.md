---
id: S2F-014
title: Emails to a member carry a signed one-click unsubscribe link and a List-Unsubscribe header
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 1, refine: 1 }
risk: auto_merge/low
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

## Review
History: round 1 (2026-12-13, head 17cf489): approve. Round 2 (2026-12-13, head ef468c0, catch-up re-check after merge of main b0ac961): approve. Round 3 (2026-12-13, head fe59423, catch-up re-check after merge of main 0695d51): approve.

Verdict: approve

Findings: none blocking.

Diff identity (catch-up, not clean per step 7: auto-merged `docs/app_map.yml` and `e2e/journeys.spec.ts`): old base af72274, old head 7751376, new main b0ac961, new head ef468c0. `git diff af72274 7751376` and `git diff b0ac961 ef468c0` differ, ignoring `index` lines, only in four `@@` hunk-header line offsets (3 in `docs/app_map.yml`, 1 in `e2e/journeys.spec.ts`). The changed lines themselves are identical, and the file list is the same 19 files (the round-1 17cf489 changes plus QA's `spec/requests/unsubscribe_headers_qa_spec.rb` from 7751376).
Auto-merged files: main's side is intact. For both files, `git diff af72274 b0ac961 -- <f>` equals `git diff 7751376 ef468c0 -- <f>` apart from hunk headers. `docs/app_map.yml` keeps main's welcome-back service, migration and admin win-back entries together with this card's `email_broadcasts` spec, summary and notes. `e2e/journeys.spec.ts` keeps main's `chooseOption` import and both of its uses (spot visibility, trip spots) together with this card's rewritten "unsubscribe" journey. The card's hunks do not use `chooseOption` or any other helper main changed in `e2e/support/journey.ts`.
Sign-up path (main's S2F-004 was rolled back for a failing sign-up smoke check): this branch does not touch the sign-up request. No changes to registrations, Devise, routes, `User` or `UserWelcomeJob`. The only nearby change is `WelcomeEmailer#send_welcome_email` calling `unsubscribable(@user)`. That mail is sent by `UserWelcomeJob.perform_later` from `User#after_confirmation`, which is asynchronous and skipped for `smoke_test?` users. With `FEATURE_SIGNED_UNSUBSCRIBE` unset in production, the change only calls `FeatureFlag.enabled?`, which cannot raise. Nothing here is a plausible cause of the S2F-004 sign-up smoke failure. If S2F-004 is reverted on main, this branch needs another catch-up, because main's `chooseOption` lines would leave `e2e/journeys.spec.ts`.
CI gate on ef468c0: completed/success (check run on head sha ef468c084b047cc6b513d69aceea37b8111a1eb6).

Round 3 (catch-up, not clean: main #266/#267 auto-merged into `docs/app_map.yml` and `e2e/journeys.spec.ts`). Old base b0ac961, old head ef468c0, new main 0695d51, new head fe59423. Diff identity: `git diff b0ac961 ef468c0` vs `git diff 0695d51 fe59423` (ignoring `index`) differ only in four `@@` hunk-header offsets (3 in app_map.yml, 1 in journeys.spec.ts); changed lines and file list (19 files) are identical, so the card's own diff is unchanged.
Merge result (`git diff ef468c0 fe59423` on the two files) is exactly main's S2F-030 change: app_map.yml gains the `content_moderation_service/*.rb` code glob, its spec glob and the moderation `notes`; journeys.spec.ts gains main's typeInto `expected:` option, the domcontentloaded wait, the two sign-up/expectFlash tests and the JPEG-size moderation check (dropping `createHash`/`UNSAFE_MARKER`). The card's `email_broadcasts` summary/spec/notes and its rewritten "unsubscribe" journey are intact in fe59423; the card's journey uses neither removed symbol (grep: none left in the file), and `typeInto`/`expectFlash` keep compatible signatures. app_map.yml parses as YAML.
CI gate on fe59423: completed/success (REST check run on fe594233114b74e27397cb32c5e514b4fc2a624c).

Round-1 checks still hold (criteria 1-4 with failing-without-change specs, no loosened assertions, no new route/env var/migration, check 7 n/a since I-007 Source: scott).

Optional (carried from round 1):
- Pinning `port:` in `signed_unsubscribe_url` is now covered by QA's `spec/requests/unsubscribe_headers_qa_spec.rb`, so this item is resolved.
- The typed-call spec renders a stand-in template; S2F-012 should assert that the win-back footer carries the typed link.

Review-only principles: 1 ok (token only, no coordinates); 2 n/a; 3 ok (spec `Rails/OutputSafety` disable: test-only markup from an app-generated URL, reason true); 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok (FeatureFlag stub controls an input, it does not replace `unsubscribable`); 10 n/a; 11 n/a (no new UI); 12 ok.

## QA
History: round 1 (2026-12-13, head 17cf489, QA spec pushed as 7751376): pass.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Flag on: 7 member emails carry signed footer link (no `type`), `List-Unsubscribe` = that URL, `List-Unsubscribe-Post: List-Unsubscribe=One-Click`, token resolves to recipient | pass | `spec/mailers/unsubscribe_headers_spec.rb` "each single-member mailer carries the signed link and both headers" (green). QA added `spec/requests/unsubscribe_headers_qa_spec.rb`: a signed-out POST to the first-follower email's `List-Unsubscribe` URL unsubscribes the recipient and leaves the follower enrolled; a non-default scheme/port in `mailer_site_url` is kept in link and header (this kills a `port:` mutation that the dev spec let survive). Live: dev server on 3024, `FEATURE_SIGNED_UNSUBSCRIBE=on`, welcome email to qa-friend: header, One-Click and footer href match; GET of the link 200 "Unsubscribe", signed-out POST 200 "Unsubscribed", qa-friend `email_enrolled` false, qa-angler unchanged (fixture restored afterwards). `FEATURE_SIGNED_UNSUBSCRIBE=admins`: qa-admin gets the header, qa-friend does not. |
| 2 | Flag off: `/email_enroll` footer, no header | pass | "flag off keeps the old footer and no header" + "asks the flag about the recipient" (green); each of the 6 existing mailer specs keeps its `/email_enroll` assertion under a flag-off stub. Live: dev with the flag unset (production default) renders no `List-Unsubscribe`. |
| 3 | Typed call always sets the `type=winback` link and headers, flag on or off; unknown type raises | pass | "a typed email always carries its typed link and headers", "rejects unknown types" (green). Mental mutations (type gated by the flag, type dropped from the URL, unknown type ignored) each fail a named example. Note: the stand-in mailer renders its own markup, not the shared footer; S2F-012 must assert its footer. |
| 4 | `/email_enroll` and `POST /email` unchanged | pass | `spec/requests/unsubscribe_spec.rb` has no diff against main and is green; `spec/requests/home_spec.rb`, e2e `pages.spec.ts` `/email_enroll`, and the e2e journey (CI Playwright green). Live GET /email_enroll 200. |

Unhappy paths: signed-out one-click POST works (spec + live); token of another member acts only on its owner (S2F-010 QA spec, green); flag `admins` is per recipient; TripSummary/IosAnnouncement are out of scope and untouched. `:app` variant / mobile: no new UI.
Gates: CI gate on 17cf489 success (Tests accompany code, RSpec incl. changed lines, Playwright, Vitest all green); `config/mutation.yml` lists no changed file. Local `bin/verify`: app map OK; non-system RSpec green, 281 failures all in `spec/system/*` (Chrome cannot start here, CI system leg green); then by hand: rubocop 0 offenses, bin/lint ok, brakeman 0 warnings, Vitest 292 passed, test hygiene clean.

Verdict: pass

## Risk
Verdict: auto_merge
Scored head fe59423 (round 3, catch-up merge of main 0695d51). Tier low, 11 structural points (+5 jobs_mail, +6 size), 19 files, 290 lines (same diff vs origin/main as round 2).
Changed-line coverage 100% (19/19); the tier needs 80%. Ruby coverage reused from the round-2 rspec run (4179 examples, 0 failures; system specs excluded, no Chrome); not re-run this round. `yarn test:coverage` passes (lines 100%). CI gate: completed/success on fe59423.
Hard stops: none. Gaps: none. Script exit 0.
History: round 1 auto_merge/low (7751376); round 2 auto_merge/low (ef468c0).

## Privacy
Privacy-auditor, head 7751376, 2026-12-13: 0 HIGH, 0 MEDIUM, 1 LOW. Pass (no HIGH).
- LOW: `app/models/concerns/email_preferences.rb:19` (unchanged here) `generates_token_for :unsubscribe` never expires, and this PR puts the token in 7 more emails; anyone with an old email can opt that member out. Opt-out only, no data exposed; deliberate per S2F-010. Note, don't block.
- Clean: no spot or coordinate data; every mailer tokenizes its own recipient (no ids from params); headers carry only the signed URL from `mailer_site_url`; nothing sent to Sentry, AI or analytics; flag-off footer keeps the old link.
- Product note: transactional mails (report under review, photo removed) now carry an opt-out-of-all link.

## Conflicts
History: round 1 (2026-12-13, catch-up to main b0ac961 after #264/#262): no conflicts, not clean (app_map.yml, journeys.spec.ts overlap), CI gate success on ef468c0. Round 2 (2026-12-13, catch-up to main 0695d51 after #267 CI imagemagick and #266 photo moderation fix): see below.

Files: none conflicted. Main also changed two files this card changes, and git merged both automatically:
- `docs/app_map.yml`: main (S2F-030 #266) added the ContentModerationService error/permanent_error files and specs plus the test_images support; this card added `spec/mailers/unsubscribe_headers_spec.rb` and a new `email_broadcasts` summary and notes. The changes touch different hunks, and both are kept.
- `e2e/journeys.spec.ts`: main (#266) added photo-moderation journey coverage and stub changes; this card rewrote the "unsubscribe" journey. The changes touch different regions, and both are kept.
- No schema or migration changes on either side.

Verification: in this cloud session Chrome is unavailable, so I did not run `bin/verify` as one command. I ran these stages by hand at fe59423: `bin/app-map --check` OK; `bin/rspec` excluding `spec/system`: 4224 examples, 0 failures, 63 pending; `bin/rubocop`: 695 files, 0 offenses. Targeted run (spec/mailers, both unsubscribe request specs, moderate_photo_job, photo_moderation_chain, content_moderation_service): 126 examples, 0 failures. I did not re-run `bin/lint`, brakeman or `yarn test`. CI covers those, plus system specs and Playwright: see `CI gate` below.

Catch-up: not clean. Old base b0ac961, old head ef468c0, new main 0695d51, new head fe59423. The merge had no conflicts, and the card's diff is identical except for hunk line offsets in app_map.yml and journeys.spec.ts (no content changes). It still fails the rule's second condition: main changed `docs/app_map.yml` and `e2e/journeys.spec.ts`, and the card's diff touches both.

Verdict: resolved
CI gate on fe59423: success.

## Release
- 2026-12-13: merged as aff20441215a2679e06169c9fe2bfca13073288a (PR 263). Previous release v140, commit 0695d51230631075100ed66d1fb28ac3202098f5 (rollback target). Flag signed_unsubscribe stays unset (off).
- Release watch (2026-12-13): Heroku v141 (aff2044, created 14:39:53Z, succeeded), previous v140 (0695d51). Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49122858672 success. Sentry watch 30 min, 16 checks: healthy. monitor.yml: no red run after release. Flag signed_unsubscribe still unset (off). Status: released
