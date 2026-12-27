---
id: S2F-125
title: Specs pin how the CAPTCHA keys, Google keys, APNs key and YouTube key behave when the variable is set, blank or unset
status: released 
idea: I-090
branch: card/S2F-125-runtime-env-specs
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-131]   # judge 2026-12-21: both may add examples to spec/requests/hotwire_native_spec.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/low
pr: 380
---

## Why
Several variables are read per request or per call, and no spec mentions them:
`TURNSTILE_SITE_KEY` and `TURNSTILE_SECRET_KEY` (specs stub `TurnstileVerifier.secret_key`
instead), `GOOGLE_KEY` (put into the Maps script tag in both application layouts),
`GOOGLE_SITE_VERIFICATION` (`layouts/_meta`), `APNS_P8_KEY` and `YOUTUBE_API_KEY`. A
renamed or blank variable would turn off the CAPTCHA, break the map, or stop push, and
every spec would still pass. Idea I-090, part 3 (runtime half). This card pins today's
behaviour and does not change it.

## Acceptance criteria
These are request specs (what the page renders) and unit specs (each lookup rule). The
rendered tags are not things a person interacts with, and Playwright cannot set server env
per test, so there is no e2e level.

1. Turnstile keys and the enforcement that follows from them (today's test env sets both
   variables to blank on purpose, so each case stubs its value explicitly):
   - Secret key: with `TURNSTILE_SECRET_KEY` set (placeholder) and credentials holding
     another value, `TurnstileVerifier.secret_key` returns the env value and `configured?`
     is true. With the variable unset (nil), it returns the credentials value. With it blank
     (`""`), `configured?` is false even though credentials hold a key (pinned, known gap).
   - Site key: the same three cases for `TurnstileVerifier.site_key` with
     `TURNSTILE_SITE_KEY` (env wins; nil falls back to credentials; `""` is returned as
     `""`).
   - Through the real lookup: with only `TURNSTILE_SECRET_KEY` stubbed (no stub of
     `secret_key`), `verify(nil)` returns false without an HTTP call. With the variable
     blank, `verify(nil)` returns true (not enforced).
   Verify: unit: `spec/services/turnstile_verifier_spec.rb` "TURNSTILE_SECRET_KEY beats credentials; unset falls back; blank turns enforcement off (known gap)" · "TURNSTILE_SITE_KEY beats credentials; unset falls back; blank is returned as blank" · "enforces only when the env secret is present"
2. `GOOGLE_SITE_VERIFICATION`: `GET /` as a guest, with the variable set to a placeholder,
   renders `<meta name="google-site-verification" content="<placeholder>">`. Unset or
   blank, no such meta tag is rendered.
   Verify: integration: `spec/requests/home_spec.rb` "renders the google-site-verification meta tag only when GOOGLE_SITE_VERIFICATION is set"
3. `GOOGLE_KEY` in both application layouts:
   - Web layout: signed in, `GET /spots` renders the Maps script tag with
     `key=<placeholder>` when the variable is set. With it unset and the `:GOOGLE_KEY`
     credential stubbed, it uses the credential. With it blank and the credential stubbed,
     the tag has an empty `key=` (pinned, known gap).
   - App layout: with the Turbo Native user agent, signed in, `GET /feed?type=public_spots`
     renders the Maps script tag with `key=<placeholder>` when the variable is set.
     `GET /spots` under the same agent renders no Maps script tag (today's
     `google_maps_needed?` rule).
   Verify: integration: `spec/requests/spots_spec.rb` "puts GOOGLE_KEY (else the credential) into the Maps script tag" · `spec/requests/hotwire_native_spec.rb` "puts GOOGLE_KEY into the native layout's Maps tag on the public-spots feed and skips it on /spots"
4. `APNS_P8_KEY`: `SendPushNotificationJob.credential('APNS_P8_KEY', :p8_key)` returns the
   env value when set, the `apns.p8_key` credential when the variable is unset *or blank*
   (`.presence`), and nil when both are missing. With both missing, `perform` sends
   nothing (asserted through the real `credentials`, with no stub of `.credentials`).
   Verify: unit: `spec/jobs/send_push_notification_job_spec.rb` "APNS_P8_KEY wins over credentials, blank falls back, both missing sends nothing"
5. `YOUTUBE_API_KEY`: `StarterFeed::YoutubeFetcher.new` with no `api_key:` argument uses
   the env value when it is set (no HTTP call is made at construction). With the variable
   unset or blank it raises `ArgumentError` naming `YOUTUBE_API_KEY`.
   Verify: unit: `spec/lib/starter_feed/youtube_fetcher_spec.rb` "reads YOUTUBE_API_KEY by default and refuses to start without it"

## Design decisions
- Stub ENV with RSpec, never by assigning it: `allow(ENV).to receive(:fetch).and_call_original`
  / `allow(ENV).to receive(:[]).and_call_original`, then `.with('NAME', nil)` or
  `.with('NAME')` for the variable under test. Match the call the code makes:
  `ENV.fetch(name, nil)` in TurnstileVerifier and YoutubeFetcher, `ENV[...]` in the
  layouts, `_meta` and the APNs job. Credentials are stubbed with
  `allow(Rails.application.credentials).to receive(:dig).and_call_original` plus a
  specific `.with(...)`, as `spec/requests/push_delivery_chain_spec.rb` does.
- Placeholders are obviously fake (`test-site-key`, `test-maps-key`,
  `test-verification-token`, `test-p8-key`). Never a real-looking key.
- Request specs sign in a user who has accepted the EULA (`ensure_eula!`), using the
  factory and sign-in helper the surrounding examples already use. Add examples inside the
  existing describe blocks. Do not change existing examples.
- Assert on the rendered HTML (`response.body` / `Nokogiri` on `script[src*="maps.googleapis.com"]`
  and `meta[name="google-site-verification"]`), not on helper internals.
- Pinned gaps (criteria 1 and 3) are positive expectations of today's result, with "known
  gap, see I-090 notes" in the description. They are not `pending`.

## Out of scope
- Changing `||` to `.presence` in TurnstileVerifier or the layouts, or any other
  behaviour. Each fix becomes its own idea.
- `APNS_KEY_ID`/`TEAM_ID`/`BUNDLE_ID`/`APNS_SANDBOX` (same lookup, and
  `push_delivery_chain_spec.rb` already covers the sandbox switch); analytics vars (already
  covered in `heic_and_analytics_helper_spec.rb`).
- Boot-time variables: S2F-124. The list file and inventory spec: S2F-123.
- Touching `.github/`, `bin/verify`, gate scripts, `.claude/`, views or app code. Skipping
  or deleting any test.

## Notes for the developer
- Code: `app/services/turnstile_verifier.rb`, `app/views/layouts/application.html.erb`
  and `application.html+app.erb` (Maps tag, `google_maps_needed?` in
  `app/helpers/application_helper.rb`), `app/views/layouts/_meta.html.erb` (rendered by
  the `home`, `public` and `application` web layouts), `app/jobs/send_push_notification_job.rb`
  and `lib/starter_feed/youtube_fetcher.rb`.
- All target spec files exist and are already mapped in `docs/app_map.yml`. No map change.
- `config/environments/test.rb` sets both Turnstile variables to `""` at boot. That is why
  the "unset" case must be stubbed to nil explicitly.
- Invariants: request specs run under prosopite. `/spots` and the public-spots feed must
  stay N+1-clean with the records you create, and you may not add allowlist entries or
  `allow_n_plus_one`. `/feed?type=public_spots` is a filtered view ranked by `FeedRanker`,
  so seed/anchor do not apply. The spot list renders `display_lat/long`; don't assert raw
  coordinates.

## Log
- 2026-12-21 refiner: created from I-090 (part 3, runtime variables). GOOGLE_KEY moved
  from `home_spec.rb` (the idea's suggestion) to spots/native specs because the `home`
  layout never renders the Maps tag.
- 2026-12-21 judge: revise (gate 1 round 1): (1) 8 criteria, cap is 6: merge 1+2+3 (Turnstile site and secret key lookup and the enforcement that follows) and 5+6 (GOOGLE_KEY in the web and app layouts), keeping every example name as a Verify. Judge filled overlaps [S2F-131] (hotwire_native_spec.rb). Otherwise sound: obviously fake placeholders, RSpec stubs not ENV assignment, EULA-agreed users, no allowlist or allow_n_plus_one, display coordinates only; flag none, hard_stop [].
- 2026-12-21 refiner: applied judge fixes (round 1): merged 1+2+3 (Turnstile site and secret key lookup and enforcement) and 5+6 (GOOGLE_KEY in the web and app layouts). Now 5 criteria, every example name kept as a Verify.
- 2026-12-21 judge: approve (gate 1 round 2): 5 observable criteria (Turnstile lookup and enforcement, site verification meta, GOOGLE_KEY in both layouts, APNS_P8_KEY, YOUTUBE_API_KEY), each with real spec paths; obviously fake placeholders, RSpec stubs, EULA-agreed users, no prosopite allowlist, display coordinates only. flag none, hard_stop [].

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/380 (branch `card/S2F-125-runtime-env-specs`, head `db9c03c4657ef5c6cd9e172edd0bf56b2e89caaa`, assignee scottmascio2115)
- Quick checks (2026-12-21): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` ("No behaviour change in app/ or lib/"), `bin/app-map --check`, `bin/test-hygiene`, rubocop on the 6 files: pass. `CI gate` on head: green (completed success).
- SPEC_CLOCK: the 6 spec files (134 examples) pass under utc-midnight, month-end, year-end and leap-day. The new examples create no dated records.
- Red first: this card is test-only and pins behaviour that already exists, so there is no failing-before-code commit. Evidence instead: with each variable renamed in the code (TURNSTILE_SITEKEY / TURNSTILE_SECRETKEY in turnstile_verifier.rb, GOOGLE_SITE_VERIFY in _meta, GOOGLE_MAPS_KEY in both application layouts, `#{env_key}_X` in SendPushNotificationJob.credential, YOUTUBE_KEY in YoutubeFetcher), `bin/rspec <6 files> -e <new names>` printed "8 examples, 8 failures", including:
  - spec/services/turnstile_verifier_spec.rb:61: expected "test-env-secret" (secret key)
  - spec/services/turnstile_verifier_spec.rb:79: expected "test-site-key"
  - spec/services/turnstile_verifier_spec.rb:92: `expect(described_class.verify(nil)).to be(false)` got true
  - spec/requests/home_spec.rb:52: `expect(set.size).to eq(1)` got 0
  - spec/requests/spots_spec.rb:40: expected "...key=test-credential-maps-key&..." to include "key=test-maps-key&"
  - spec/requests/hotwire_native_spec.rb:36: expected "...js?key=&libraries..." to include "key=test-maps-key&"
  - spec/jobs/send_push_notification_job_spec.rb:89: expected "test-p8-key"
  - spec/lib/starter_feed/youtube_fetcher_spec.rb:35: ArgumentError 'YOUTUBE_API_KEY is required' raised for the set value
  Code then restored with `git checkout -- app lib`; no app change is committed.
- bin/e2e: not applicable (the card has no e2e level: no interaction, and Playwright cannot set server env per test).
- Files changed: spec/services/turnstile_verifier_spec.rb, spec/requests/home_spec.rb, spec/requests/spots_spec.rb, spec/requests/hotwire_native_spec.rb, spec/jobs/send_push_notification_job_spec.rb, spec/lib/starter_feed/youtube_fetcher_spec.rb. No app_map change (all files already mapped).
- For the reviewer:
  - The APNs example is in a new top-level `RSpec.describe SendPushNotificationJob, '.credential'` group in the same file, because the file's top-level `before` stubs `.credentials`. The other three APNs values are stubbed present, and `configured?` is shown true with the p8 key set, so the "sends nothing" result comes from the missing p8 key alone.
  - The YouTube default is asserted through the outgoing search query (`key: 'test-youtube-key'`), not through the instance variable. No HTTP call is made at construction.
  - The hotwire_native example is added in `describe 'app variant layout'` and asserts only the Maps tag and the `hotwire-native` body class. It does not touch the abraham tag (S2F-136 / PR 376). S2F-131 may add examples to the same file; this one sits after "keeps the web nav bar for browser user agents".
  - Known gaps (blank TURNSTILE_SECRET_KEY turns enforcement off; blank GOOGLE_KEY leaves `key=` empty instead of using the credential) are positive expectations, labelled "known gap, see I-090 notes".

## Review
Round 1 (2026-12-21, reviewer): main `0bb0e761`, head `db9c03c4` (merge-base = main).

Verdict: approve

Findings: none.

- Scope: six spec files only, 186 added lines, no deletions; no app, lib, view, `.github/`, gate or app-map change. Existing examples untouched.
- AC 1-5: each Verify example exists under the named file and title. ENV is stubbed via `allow(ENV).to receive(:fetch|:[])` matching the call the code makes; credentials via `dig` stubs; placeholders are obviously fake; pinned gaps are positive expectations labelled "known gap, see I-090 notes", not `pending`. The APNs example sits in its own describe, so the real `.credentials` and `configured?` run (no stub of the thing under test).
- Reproduced: worktree at head, own test DB: the 6 files give 134 examples, 0 failures. Independent mutation (`.presence` dropped in `SendPushNotificationJob.credential`; `.presence` added to both Turnstile lookups and the web-layout `GOOGLE_KEY`; native `/spots` rule removed from `google_maps_needed?`; `_meta` condition changed; YouTube `blank?` -> `nil?`): 7 of the 8 new examples fail. The 8th ("enforces only when the env secret is present") is unaffected by those mutations by design and is covered by the developer's rename evidence. Code restored.
- CI: `CI gate` on `db9c03c4` completed / success.
- Test-first (check 11): test-only card pinning existing behaviour, so no code commit to precede; `Red first:` gives rename evidence per example, matching what I reproduced. No e2e level is justified in the card (no interaction; Playwright cannot set server env per request). No new route or controller action.
- Commit message and PR body: no personal details.

Optional:
- `spec/jobs/send_push_notification_job_spec.rb:111`: the device token is created after `configured?` is already false, so `perform` returns before reading tokens; the `Apnotic::Connection` assertion still proves nothing is sent, but the token adds nothing.
- `spec/services/turnstile_verifier_spec.rb:92`: the criterion says "only TURNSTILE_SECRET_KEY stubbed"; the example also stubs the credential to nil. That is needed for a deterministic result and does not stub `secret_key`, so it is in the spirit of the criterion.

Review-only principles: 1 ok (no coordinates asserted; spot names only) · 2 n/a · 3 ok (no disabled checks, no allowlist or `allow_n_plus_one`) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (mutation reproduced; no stub replaces the lookup under test) · 10 n/a · 11 n/a (no UI) · 12 ok

## QA
History: round 1 (2026-12-21, qa): pass, head db9c03c4 -> 863b6f1b (QA test-only commit pushed).

Worktree `/home/user/wt/qa-S2F-125` (detached, own DB `spot2fish_test_qa125`). The 6 card spec files: 134 examples, 0 failures, unchanged under SPEC_CLOCK default, utc-midnight, month-end, year-end and leap-day (the new examples create no dated records). `CI gate`, `Tests accompany code`, RSpec (both legs) green on db9c03c4. Mutation check: n/a (only spec files changed, no `config/mutation.yml` subject touched).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Turnstile secret/site key lookup + enforcement | pass | `spec/services/turnstile_verifier_spec.rb` "TURNSTILE_SECRET_KEY beats credentials; ..." / "TURNSTILE_SITE_KEY beats credentials; ..." / "enforces only when the env secret is present". Mutations by hand: dropping `return false if token.blank?` -> caught by `not_to have_received(:post)`; `.presence` on the lookups -> known-gap lines fail. QA added (independent, through the real page and controller): `spec/requests/registrations_spec.rb` "Turnstile driven by the TURNSTILE_* environment variables" (2 examples): env set -> landing page widget carries `data-turnstile-sitekey-value="test-site-key"` + loader script, token-less sign-up refused, token sign-up sends `secret: "test-env-secret"` to Cloudflare; both blank -> no widget, token-less sign-up succeeds. Proven to fail with `TURNSTILE_SECRETKEY` rename, `TURNSTILE_SITEKEY` rename, `configured?` -> `secret_key.nil?`, and a hard-coded secret (code restored each time). |
| 2 | GOOGLE_SITE_VERIFICATION meta tag | pass | `spec/requests/home_spec.rb` "renders the google-site-verification meta tag only when GOOGLE_SITE_VERIFICATION is set" (set / nil / "" asserted on parsed HTML). |
| 3 | GOOGLE_KEY in web + app layouts | pass | `spec/requests/spots_spec.rb` "puts GOOGLE_KEY (else the credential) into the Maps script tag" (env / credential / blank known gap); `spec/requests/hotwire_native_spec.rb` "puts GOOGLE_KEY into the native layout's Maps tag ..." (feed tag with key, none on native /spots). Signed-in, EULA-agreed users; no prosopite opt-outs. |
| 4 | APNS_P8_KEY lookup + no send | pass | `spec/jobs/send_push_notification_job_spec.rb` "APNS_P8_KEY wins over credentials, blank falls back, both missing sends nothing" (real `.credentials`; `all?` -> `any?` in `configured?` would fail it). |
| 5 | YOUTUBE_API_KEY default | pass | `spec/lib/starter_feed/youtube_fetcher_spec.rb` "reads YOUTUBE_API_KEY by default and refuses to start without it" (key asserted on the outgoing query; nil and "" raise ArgumentError naming the variable). |

Not applicable: UI run / screenshots (no user-visible change; card has no e2e level), flag (none), iOS (false). Unhappy paths: blank/unset per variable covered in each example; signed-out + blank-env sign-up covered by the QA registrations examples.

Ran: `bin/verify --fast` (pass), `bin/spec-for --no-system` over the 7 spec files (1134 examples, 0 failures), `bin/rubocop` + `bin/test-hygiene` on the new spec (clean). Full `bin/verify` not run (CI gate on the new head is the full run). Test-only commit pushed: 863b6f1b; orchestrator should re-score risk on the new head.

Verdict: pass

## Risk
Verdict: auto_merge

Tier low; 6 structural points (size only), 7 files, 245 lines, all under `spec/` (test-only: no app, lib, view, migration, `.github/` or gate change). Changed-line coverage 100.0% (0/0 executable lines changed), tier needs 80%. Hard stops: none. Gaps: 0.

- Local run on head 863b6f1b (worktree `/home/user/wt/risk-S2F-125`, own DB): the 7 card spec files pass, 0 failures. Full suite and system specs were not run locally; `CI gate` is the full run.
- `CI gate` on 863b6f1b: completed / success (all workflows that apply succeeded).
- Sanity check: no raise. Test-only diff, placeholders are obviously fake, no new route or public page, no coordinates asserted.
- `bin/risk-score` exit 0. Detail: `tmp/risk-S2F-125.json` in the risk worktree.

## Conflicts
Catch-up review (2026-12-22, reviewer): batch PR 411, branch `claude/test-batch-2026-12-22`, main `32868fd3`, head `7eb2772a` (merge-base = main). S2F-125 arrives as PR 380 head `863b6f1b` (PR base `0bb0e761`) in merge `456a4d2a`.

Verdict: approve

- Resolved hunks: `spec/requests/home_spec.rb` keeps all of main's S2F-163 ref examples ("remembers a known ref ...", "unknown ref ...", "keeps the remembered ref ...") unchanged, with the S2F-125 GOOGLE_SITE_VERIFICATION example after them in the same `describe 'GET /'`. That example stubs `ENV[]` per example only (`and_call_original`, then one key), so it shares no setup with the ref examples. `spec/requests/registrations_spec.rb` keeps main's `describe 'arriving at the sign-up page from a shared catch link'` (its `before { get ... ref: 'catch_share' }` included) intact. The QA "Turnstile driven by the TURNSTILE_* environment variables" describe is a sibling of it, not nested inside, so the signup-ref session setup does not apply to the Turnstile examples. Its `before` (credentials `dig` -> nil, `ENV.fetch` call-original) and `stub_turnstile_env` stay scoped to that describe, and `sign_up_params` is the file-level helper. Neither file loses or changes a line: `git diff 32868fd3 7eb2772a` on both files shows additions only.
- Union check: for each of the 12 merges, the `+`/`-` lines per file of `git diff <merge>^1 <merge>` match those of `git diff $(merge-base <PR head> main) <PR head>` for all 12 PRs. No file differs, and no merge adds a file outside its PR. The total diff against main is 45 files under `spec/`, `e2e/`, `docs/app_map.yml` and `docs/env_vars.yml` only. Its 5 removed lines are the PRs' own edits (the journeys import line, two `puma_config_spec` lines, the floor.rb SSRF comment). No example was dropped.
- Shared files: `spec/coverage/floor.rb` adds location_refresh and png_chunk_checksums (S2F-127) and public_page_fetcher with a reworded SSRF comment (S2F-142), which read coherently. `docs/app_map.yml`: each addition is in its own feature, and `bin/app-map --check` passes. `e2e/journeys.spec.ts`: the S2F-131 iOS journey is appended after the last test inside `angler journeys`, and `NATIVE_USER_AGENT` is imported.
- Ran in `/home/user/wt/test-batch` (DB `spot2fish_test_testbatch`): home + registrations specs gave 33 examples, 0 failures (random order). `coverage_floor_spec`, `location_refresh`, `png_chunk_checksums` and `public_page_fetcher` gave 87 examples, 0 failures. `spec/config` + `sentry_spec` (env inventory against main's code) gave 171 examples, 0 failures.
- `CI gate` on `7eb2772a`: success.

## Batch PR 411 risk
Verdict: auto_merge

History: 2026-12-22 round 1: auto_merge/medium, head `7eb2772a`, base `32868fd3`, no gaps, no hard stops.

2026-12-22, risk-scorer, round 2. PR 411, branch `claude/test-batch-2026-12-22`, head `aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b`, base main `95300df524f95b09df3c9d2c93a631eac96033b9` (merge-base = main). Holds S2F-121, 122, 123, 124, 125, 127, 128, 131, 133, 135, 142, 143.

- Tier medium; 25 structural points, all size (20 for 4266 lines, 5 for 45 files). Test-only against main: `spec/`, `e2e/`, `docs/app_map.yml`, `docs/env_vars.yml`; no app, lib, config, migration, `.github/`, script or gate-path change.
- Changed-line coverage 100.0% (0/0 executable lines changed), tier needs 90%. Gaps: 0. Hard stops: none. No disabled or focused test found in added lines, no test file deleted.
- Catch-up merge since round 1: the batch's added and removed lines against its base are identical before (`32868fd3..7eb2772a`) and after (`95300df5..aca31fe9`). `e2e/journeys.spec.ts` changed on both sides; against current main the batch only adds (one import name and the two S2F-131 journeys), and `Playwright e2e` is green on this head. `bin/app-map --check` passes.
- Local run on the head (`/home/user/wt/test-batch`, DB `spot2fish_test_testbatch`): `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` gave 6026 examples, 0 failures, 63 pending; whole-app lines 98.19%, branches 91.95%. System specs were not run locally (cloud session); `CI gate` covers them.
- The three `CRITICAL_FILES` floors the batch adds in `spec/coverage/floor.rb` (100/100) are met: lines 15/15, 15/15, 75/75; branches 4/4, 7/7, 20/20 (`location_refresh.rb`, `png_chunk_checksums.rb`, `public_page_fetcher.rb`).
- `CI gate` on `aca31fe9`: completed / success; `RSpec (system)`, `Playwright e2e` and `gitleaks` also success, no failed check.
- `bin/risk-score --base origin/main --head HEAD` exit 0. Detail: `tmp/risk-batch411.json` in the test-batch worktree. No raise on sanity check.

## Batch PR 411 re-review
Verdict: approve

2026-12-22, code reviewer, after the catch-up merge (step 7). Old: base `32868fd3`, head `7eb2772a` (approved earlier). New: main `95300df5`, head `aca31fe9` (merge of origin/main, no conflicts).

- `bin/catch-up-check` said not clean only because `e2e/journeys.spec.ts` changed on both sides (main: S2F-152 crew PB chip journey). `docs/app_map.yml` changed on both sides too and its own added/removed lines are identical.
- Every other file in `git diff 95300df5 aca31fe9` has a diff identical to `git diff 32868fd3 7eb2772a` (ignoring `index` lines), and the `--stat` file lists match. So the batch is still the 12 PRs' union and nothing else.
- `e2e/journeys.spec.ts`: the batch's added/removed lines are identical before and after (the `NATIVE_USER_AGENT` import added to the line-3 import, and the S2F-131 iOS app-variant journey at the end of the describe block); only context and line numbers moved. Main's hunk (lines 2134-2190 in the merge) matches `95300df5` byte for byte, so the PB journey is intact. Main touched no imports and added no helper, so nothing is duplicated or clashing; `NATIVE_USER_AGENT` is imported once. No duplicate test titles.
- Fixtures: both journeys seed through `seedAnglers(runId(testInfo), ...)`. `runId` is unique per test, viewport and retry, so emails and spot names (`App Cove ${run}`) cannot collide, even though both use the `angler` key.
- `CI gate` on `aca31fe9`: completed / success (REST check-runs).

Diff identity: same apart from the both-sides merge in `e2e/journeys.spec.ts`, which merged cleanly. The earlier approve stands.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 380), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
