---
id: S2F-139
title: A blank TURNSTILE_SECRET_KEY, TURNSTILE_SITE_KEY or GOOGLE_KEY no longer switches the CAPTCHA off or empties the Maps key; the credentials are used instead
status: ready_to_release
idea: I-097
branch: card/S2F-139-blank-env-falls-back-to-credentials
depends_on: [S2F-125, S2F-121, S2F-123]   # S2F-125 (PR 380): flips its known-gap examples · S2F-121: its "forces Turnstile off" example changes with test.rb · S2F-123: docs/env_vars.yml read_in for TURNSTILE_* changes
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-121, S2F-123, S2F-125, S2F-131]   # config/environments/test.rb + spec/config/test_environment_spec.rb; docs/env_vars.yml; turnstile/spots/registrations specs; spec/requests/hotwire_native_spec.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, frontend]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 414
---

## Why
Both lookups use `ENV... || credentials`, and a blank string is truthy in Ruby. So a blank
`TURNSTILE_SECRET_KEY` makes `TurnstileVerifier.configured?` false and switches the sign-up,
sign-in and guest-Skipper CAPTCHA off, even when the credentials hold a key. A blank
`TURNSTILE_SITE_KEY` renders the widget with an empty site key. A blank `GOOGLE_KEY` renders
the Maps script with `key=` empty in both application layouts. S2F-125 (PR 380) pinned all
three as known gaps. Idea I-097.

The test environment relies on the gap today: `config/environments/test.rb` assigns both
Turnstile variables `''` so the CAPTCHA stays off. Once blank means unset, that no longer
works (the lookup falls through to the committed credentials), so the test environment
needs its own explicit off switch.

## Acceptance criteria
No e2e level: Playwright cannot set server env per test, and with normal configuration the
page a person sees does not change. Request specs cover what the pages render.

1. Secret key: `TURNSTILE_SECRET_KEY` set (placeholder) wins over the credential; unset (nil)
   falls back to the credential; blank (`""`) and whitespace-only (`"  "`) also fall back to
   the credential, and `configured?` is true in all three cases. With the variable blank and
   no credential, `secret_key` is nil and `configured?` is false.
   Verify: unit: `spec/services/turnstile_verifier_spec.rb` "TURNSTILE_SECRET_KEY beats credentials; unset or blank falls back to them" (replaces the S2F-125 known-gap example "TURNSTILE_SECRET_KEY beats credentials; unset falls back; blank turns enforcement off (known gap...)")
2. Site key: the same cases for `TurnstileVerifier.site_key` and `TURNSTILE_SITE_KEY` (env
   wins; nil, `""` and `"  "` return the credential; blank with no credential returns nil).
   Verify: unit: `spec/services/turnstile_verifier_spec.rb` "TURNSTILE_SITE_KEY beats credentials; unset or blank falls back to them" (replaces the S2F-125 known-gap example)
3. Enforcement through the real lookup (no stub of `secret_key` or `configured?`): with
   `TURNSTILE_SECRET_KEY` blank and the credential present, `verify(nil)` returns false
   without an HTTP call. Through the pages: with both variables blank and both credentials
   present, `GET /` renders the widget carrying the credential site key, a token-less sign-up
   is refused (no `User` created) and a sign-up with a token sends the credential secret to
   Cloudflare (stubbed `post`). With variables and credentials all blank or nil, no widget
   is rendered and a token-less sign-up succeeds (the existing S2F-125 QA example, unchanged
   in meaning).
   Verify: unit: `spec/services/turnstile_verifier_spec.rb` "enforces when the env secret or the credential is present" (replaces "enforces only when the env secret is present") · integration: `spec/requests/registrations_spec.rb` "with both variables blank, falls back to the credential keys and enforces the CAPTCHA"
4. The test environment keeps the CAPTCHA off, whatever the keys: with
   `config.x.turnstile_disabled` true, `configured?` is false even when `TURNSTILE_SECRET_KEY`
   and the credential are both present (placeholders), so `verify(nil)` returns true and no
   widget or Turnstile script is rendered. A `RAILS_ENV=test` boot started with
   `TURNSTILE_SITE_KEY=from-shell` and `TURNSTILE_SECRET_KEY=from-shell` reports
   `config.x.turnstile_disabled` true and `TurnstileVerifier.configured?` false.
   Verify: unit: `spec/services/turnstile_verifier_spec.rb` "stays off while config.x.turnstile_disabled is set, whatever the keys" · `spec/config/test_environment_spec.rb` "forces Turnstile off, overriding keys from the shell" (S2F-121 example, its probe and expectations updated to the switch)
5. `GOOGLE_KEY` in both layouts: web layout (`GET /spots`, signed in): set gives
   `key=<placeholder>`; unset, blank and whitespace-only each give `key=<credential>`.
   App layout (Turbo Native user agent, `GET /feed?type=public_spots`): blank gives
   `key=<credential>`; the existing "set" and "no Maps tag on native /spots" assertions stay.
   Verify: integration: `spec/requests/spots_spec.rb` "puts GOOGLE_KEY (else the credential, also when blank) into the Maps script tag" (replaces the S2F-125 example with the known-gap line) · `spec/requests/hotwire_native_spec.rb` "puts GOOGLE_KEY into the native layout's Maps tag on the public-spots feed and skips it on /spots" (gains the blank case)

## Design decisions
- Blank means unset: `ENV.fetch('TURNSTILE_SECRET_KEY', nil).presence || credentials...` and
  the same for `TURNSTILE_SITE_KEY` in `app/services/turnstile_verifier.rb`; in both layouts
  `ENV['GOOGLE_KEY'].presence || Rails.application.credentials.dig(:GOOGLE_KEY)`. Keep the
  exact read calls (`ENV.fetch(name, nil)` in the verifier, `ENV['GOOGLE_KEY']` in the
  layouts) so the S2F-125 stubs still match and the S2F-123 inventory keeps finding each read
  in the same file. Apply `.presence` to the credential side too, so a blank credential
  gives nil rather than `""`.
- Test-environment off switch: in `config/environments/test.rb` replace the two
  `ENV['TURNSTILE_*'] = ''` assignments with `config.x.turnstile_disabled = true` and update
  the comment above it. `TurnstileVerifier.configured?` becomes
  `!Rails.configuration.x.turnstile_disabled && secret_key.present?`. Do not set the switch in
  `config/application.rb` or any other environment (an unset `config.x` key is nil, so
  development and production are unaffected). Do not add a new environment variable.
- Put the switch in `configured?` only. `verify` and the views already go through
  `configured?`, and the specs that stub `configured?`/`verify` directly
  (`font_loading_spec`, `sentry/error_context_spec`, `sessions_spec`, `smoke_*_spec`,
  `ai_*_spec`) keep working unchanged.
- Specs that exercise the real lookup (criteria 1-3 and the S2F-125 QA examples in
  `registrations_spec.rb`) turn the switch off with
  `allow(Rails.configuration.x).to receive(:turnstile_disabled).and_return(false)`. Never
  assign `Rails.configuration.x...` or `ENV[...]` in a spec.
- Stubs and placeholders follow S2F-125: `allow(ENV).to receive(:fetch|:[]).and_call_original`
  plus a specific `.with`; credentials via `allow(Rails.application.credentials).to
  receive(:dig).and_call_original` plus `.with(:turnstile, :secret_key)` etc.; obviously fake
  placeholders (`test-env-secret`, `test-credential-secret`, `test-site-key`,
  `test-maps-key`, `test-credential-maps-key`). Never a value from real credentials.
- `docs/env_vars.yml` (S2F-123): drop `config/environments/test.rb` from `read_in` of both
  `TURNSTILE_*` entries, drop "the test environment blanks it" from their `purpose`, and say
  in `when_unset` that a blank value counts as unset. Same `when_unset` note for
  `GOOGLE_KEY`. Names and meanings only, no value, default or number.
- Update the comment in `turnstile_verifier.rb` (header) to say blank counts as unset and
  tests switch it off with `config.x.turnstile_disabled`.
- Judge: open question answered "no, proceed". Not a hard stop: turning on a CAPTCHA that the
  credentials already configure is none of secrets, billing/AI spend, user data deletion, App
  Store or the loop's gates, and it is reversible. Evidence it is live in production today:
  the production smoke suite carries a scoped Turnstile bypass for its login
  (`Users::SessionsController#smoke_login_bypass?`, SmokeGate) and `e2e/smoke.spec.ts` avoids
  waiting on Turnstile's third-party script on the live sign-up page, neither of which would be
  needed if the secret were blank. A blank secret means no widget, so the live page answers the
  question without reading any config value.
- Judge: pre-merge check, for the releaser (before merge, not a criterion): fetch the live
  landing page `/` signed out (`bin/post-deploy-check` host, or the latest green `smoke.yml`
  run) and confirm the `cf-turnstile` widget and the challenges.cloudflare.com script are
  present. Record only "present"/"absent" in `## Release`, never the site key. If absent,
  do not merge: set `status: needs_scott`, `hard_stop: [product]`, and ask Scott whether
  Turnstile is off in production on purpose.
- Judge: `GOOGLE_KEY` needs no check: a blank key today renders a broken Maps script, so the
  fallback can only repair it.
- Judge: `flag: none` stands (with production as confirmed above, no page changes; same
  precedent as S2F-112/S2F-136). `config.x.turnstile_disabled` in `test.rb` is test
  configuration, not a loop gate; the CI step that greps `log/test.log` for the smoke bypass
  line must stay green (the bypass runs before `TurnstileVerifier.verify`, so it should).

## Open question (gate 1)
- Is either `TURNSTILE_SECRET_KEY` or `TURNSTILE_SITE_KEY` set to an empty value in
  production on purpose, as a way to switch the CAPTCHA off? If so, this card turns the
  CAPTCHA on for every sign-up, sign-in and guest Skipper prompt the moment it deploys. No
  agent may read config values, so only Scott can answer. The card assumes "no" (credentials
  are meant to be live in production, per the `test.rb` comment). Same question, lower
  stakes, for `GOOGLE_KEY` (a blank one today renders a broken Maps script, so falling back
  can only help).

## Out of scope
- `config/credentials*`, `config/master.key`, any credential value: not read, not edited
  (editing them would make this a `secrets` hard stop).
- `APNS_*` (already uses `.presence`), `YOUTUBE_API_KEY` (already refuses blank),
  `GOOGLE_SITE_VERIFICATION` (already renders nothing when blank).
- `TEST_DATABASE_NAME=""` (S2F-124 QA known gap): its own idea.
- A Turnstile helper/partial redesign, CSP changes, `config/environments/development.rb`.
- Numeric env vars (S2F-140) and device-token length (S2F-141).

## Notes for the developer
- Files: `app/services/turnstile_verifier.rb`, `app/views/layouts/application.html.erb`
  (line with the Maps script), `app/views/layouts/application.html+app.erb` (same),
  `config/environments/test.rb`, `docs/env_vars.yml`; specs
  `spec/services/turnstile_verifier_spec.rb`, `spec/requests/registrations_spec.rb`,
  `spec/requests/spots_spec.rb`, `spec/requests/hotwire_native_spec.rb`,
  `spec/config/test_environment_spec.rb`. All are already mapped in `docs/app_map.yml`
  (accounts, ui_shell, platform); no map change unless a new file is added.
- Merge order: S2F-125, S2F-121 and S2F-123 must be on `main` first; this card edits their
  examples and list. Write the flipped examples first and see them fail on `main` (red),
  then make the change.
- The S2F-121 boot probe reads `ENV['TURNSTILE_*']` values from the booted app. After this
  card those keys are whatever the shell passed (`from-shell`), so change the probe to read
  `Rails.configuration.x.turnstile_disabled` and `TurnstileVerifier.configured?` instead,
  and drop the `*_env => ''` expectations.
- `bin/e2e` boots the test environment, so Playwright keeps the CAPTCHA off through the
  switch. Run `bin/e2e e2e/journeys.spec.ts -g "sign"` once to confirm sign-up journeys are
  unaffected.
- Invariants: request specs run under prosopite (no allowlist, no `allow_n_plus_one`);
  signed-in users have accepted the EULA (`ensure_eula!`); spot pages render
  `display_lat/long` only, do not assert coordinates. No value of any key in the diff, the
  PR body or a log line (`docs/untrusted_input.md`, operations signals rule).

## Log
- 2026-12-21 refiner: created from I-097 (picked by the orchestrator over the judge's skip; work/decisions.md 2026-12-21). Added S2F-121 and S2F-123 to depends_on beyond the requested S2F-125, because the test.rb switch changes S2F-121's example and the S2F-123 list's read_in.

- 2026-12-21 judge: approve (gate 1): 5 observable criteria with real Verify paths, one PR, no migration, overlaps filled; open question answered no with a releaser pre-merge check (widget present on the live landing page, else needs_scott with hard_stop [product]); flag none, hard_stop [] (no config/credentials* edit, else secrets).

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/414 (branch `card/S2F-139-blank-env-falls-back-to-credentials`, head 0d1ec915). **Stacked on PR 411** (`claude/test-batch-2026-12-22`, head 7eb2772a, carries S2F-121/123/125): branched from it, must merge after it.
- Quick checks (2026-12-22): `bin/verify --fast` passed, `bin/lint` passed, `bin/tests-accompany-code --base origin/main` passed (exit 0), `bin/app-map --check` OK. No `app/javascript/` change. `turnstile_verifier.rb` and the layouts are not mutation subjects in `config/mutation.yml`.
- SPEC_CLOCK: utc-midnight, month-end, year-end, leap-day: verifier, registrations, spots and hotwire_native specs, 122 examples, 0 failures each. (No dated records added.)
- CI gate: green on head 0d1ec915 (2026-12-22); no other check red.
- Red first (commit b2247e6a, run on 7eb2772a plus the specs only):
  - `bin/rspec spec/services/turnstile_verifier_spec.rb:66` "TURNSTILE_SECRET_KEY beats credentials; unset or blank falls back to them": `expect(described_class.secret_key).to eq('test-credential-secret'), "env \"\""` failed (got "")
  - `bin/rspec spec/services/turnstile_verifier_spec.rb:88` "TURNSTILE_SITE_KEY beats credentials; unset or blank falls back to them": `expect(described_class.site_key).to eq('test-credential-site-key')` failed (got "")
  - `bin/rspec spec/services/turnstile_verifier_spec.rb:107` "enforces when the env secret or the credential is present": `expected false` from `verify(nil)` (got true)
  - `bin/rspec spec/services/turnstile_verifier_spec.rb:126` "stays off while config.x.turnstile_disabled is set, whatever the keys": `expect(Rails.configuration.x.turnstile_disabled).to be(true)`, expected true
  - `bin/rspec spec/config/test_environment_spec.rb:85` "forces Turnstile off, overriding keys from the shell": expected ... to include {"turnstile_disabled" => true} (got `{}`)
  - `bin/rspec spec/requests/spots_spec.rb:40`: expected "...js?key=&libraries=places..." to include "key=test-credential-maps-key&"
  - `bin/rspec spec/requests/hotwire_native_spec.rb:36`: expected "...js?key=&libraries=places..." to include "key=test-credential-maps-key&"
  - `bin/rspec spec/requests/registrations_spec.rb:251` "with both variables blank, falls back to the credential keys and enforces the CAPTCHA": `expect(widget.size).to be >= 1` got 0
  - `bin/rspec spec/requests/registrations_spec.rb:288` "with config.x.turnstile_disabled set, renders no widget whatever the keys": `expect(response.parsed_body.css('div.cf-turnstile')).to be_empty` (widget rendered with the stubbed site key)
  - Guards that pass before and after on purpose (they catch the naive `!config.x.turnstile_disabled`): unit "enforces in other environments, where config.x.turnstile_disabled is unset"; `spec/config/production_environment_spec.rb` "enforces Turnstile once a secret key is set (the test-only off switch is not set)"; request "with variables and credentials all blank, renders no widget and lets a token-less sign-up through".
- bin/e2e: no e2e specs added (card: no e2e level). `bin/e2e e2e/journeys.spec.ts -g "sign"` could not run locally: the Playwright Chromium build it wants is not installed in this sandbox (`Executable doesn't exist at /opt/pw-browsers/chromium_headless_shell-1255/...`), every test failed at browser launch in 2ms. CI's e2e workflow runs the journeys under the new switch.
- Files: `app/services/turnstile_verifier.rb`, `app/views/layouts/application.html.erb`, `app/views/layouts/application.html+app.erb`, `config/environments/test.rb`, `docs/env_vars.yml`; specs `spec/services/turnstile_verifier_spec.rb`, `spec/requests/registrations_spec.rb`, `spec/requests/spots_spec.rb`, `spec/requests/hotwire_native_spec.rb`, `spec/config/test_environment_spec.rb`, `spec/config/production_environment_spec.rb` (all already mapped; no app map change).
- For the reviewer:
  1. **Deviation from the design, on purpose.** The card says an unset `config.x` key is nil. It is not: `Rails::Application::Configuration::Custom` answers an empty `ActiveSupport::OrderedOptions` (truthy). The red boot probe showed `"turnstile_disabled" => {}`. With the designed `!Rails.configuration.x.turnstile_disabled && ...`, Turnstile would have been off in development and **production**. `configured?` is `Rails.configuration.x.turnstile_disabled != true && secret_key.present?`. Pinned by the unit guard (OrderedOptions/nil/false all enforce) and by a real production boot (`overrides` variant gains a fake `TURNSTILE_SECRET_KEY`, expects `configured?` true).
  2. The existing `.verify` "when a secret key is configured" context stubs `secret_key` only, so it now also stubs the switch to false (same as the design's rule for specs that exercise enforcement). Its expectations are unchanged.
  3. The S2F-125 QA example "with both variables blank, renders no widget..." changed meaning under this card (blank now falls back), so it is split: blank variables with credentials present now enforce (criterion 3), and variables blank with credentials blank or nil keep the old "no widget, sign-up let in" outcome.
  4. Releaser pre-merge check from the judge still applies: the live landing page must show the widget and the Cloudflare script before merge.

## Review
History: round 1 (2026-12-22): approve, head 0d1ec915 (range 7eb2772a..0d1ec915), no findings.

Round 2 (2026-12-22, code-reviewer): re-review after the catch-up merge with main 7d1dca60.

Diff identity: same. old base 7eb2772a, old head 0d1ec915, new main 7d1dca60, new head 502602f1. `bin/catch-up-check --old-base 7eb2772a --old-head 0d1ec915 --new-main 7d1dca60 --new-head 502602f1` printed `Catch-up: clean`. The merge base of 502602f1 with main is 7d1dca60. I read the card's changed files again (`app/services/turnstile_verifier.rb`, both layouts, `config/environments/test.rb`, `docs/env_vars.yml` and the six spec files). They match round 1.

CI gate on 502602f1: completed, success.

Verdict: approve (kept from round 1)

Findings: none.

Notes:
- Main has since moved to 5fca45fa (PR 416, blog sort). A trial merge of 502602f1 with it is clean and touches none of this card's files.
- Releaser: the judge's live landing-page check before merge (widget and Cloudflare script present) still applies.

Review-only principles: 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 n/a · 12 ok (carried from round 1, since the diff is unchanged)

## QA
- History: round 1 (this one), 2026-12-22, head 0d1ec915.

No tests added, nothing pushed (head unchanged at 0d1ec915). Worktree /home/user/wt/S2F-139, test DB `spot2fish_test_s2f139`.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Secret key: env wins; nil, `""`, `"  "` fall back to credential; blank+no credential gives nil / off | pass | `spec/services/turnstile_verifier_spec.rb` "TURNSTILE_SECRET_KEY beats credentials; unset or blank falls back to them" passes. Local mutations killed: dropping `.presence` on the env side (3 failures) and on the credential side (1 failure). Dev boot with `TURNSTILE_SECRET_KEY="  "` now gives `configured?` false and no widget, same as unset (before the fix, whitespace counted as a configured secret). |
| 2 | Site key: same cases for `site_key` | pass | Same spec, "TURNSTILE_SITE_KEY beats credentials; unset or blank falls back to them". Dropping `.presence` on the credential site key is killed (1 failure). |
| 3 | Real-lookup enforcement through pages | pass | Unit "enforces when the env secret or the credential is present"; `spec/requests/registrations_spec.rb` "with both variables blank, falls back to the credential keys and enforces the CAPTCHA" checks the widget carries the credential site key, that a token-less sign-up creates no User, and that a sign-up with a token posts the credential secret. "with variables and credentials all blank..." keeps the old meaning. Live dev boot: this sandbox has no `config/master.key`, so credentials are empty. The live fallback to a real credential could not be shown and is proven by the stubbed specs only. |
| 4 | Test env keeps CAPTCHA off whatever the keys | pass | Unit "stays off while config.x.turnstile_disabled is set, whatever the keys"; `spec/config/test_environment_spec.rb` "forces Turnstile off, overriding keys from the shell"; registrations "with config.x.turnstile_disabled set, renders no widget whatever the keys" (no widget, no Cloudflare script). Independent probe `TURNSTILE_SITE_KEY=from-shell TURNSTILE_SECRET_KEY=from-shell RAILS_ENV=test bin/rails runner` gives `turnstile_disabled` true and `configured?` false. Dev boot: `config.x.turnstile_disabled` is an empty OrderedOptions (not true), so dev and prod are unaffected, as the Dev note says. The naive `!switch` mutation is killed. The production boot spec "enforces Turnstile once a secret key is set" passes. |
| 5 | `GOOGLE_KEY` in both layouts | pass | `spec/requests/spots_spec.rb` "puts GOOGLE_KEY (else the credential, also when blank) into the Maps script tag" covers set, nil, `""` and `"  "`. `spec/requests/hotwire_native_spec.rb` "puts GOOGLE_KEY into the native layout's Maps tag..." covers the blank case. Removing `.presence` from either layout is killed (1 failure each). |

Live dev-server probe (PORT 3039, private dev DB `spot2fish_dev_s2f139`, dev login; script `/tmp/qa139/probe.sh`; values below are QA placeholders):
- unset / `""` / `"  "` (all three variables): 0 `cf-turnstile` divs, no Turnstile script, web `/spots` and native `/feed?type=public_spots` Maps tag `key=&`. With no credentials in this sandbox, blank and whitespace now behave exactly like unset.
- set (`qa-site-key`, `qa-secret`, `qa-maps-key`): 2 widget divs carrying `qa-site-key`, Turnstile script present, both Maps tags `key=qa-maps-key&`.

Other checks:
- SPEC_CLOCK utc-midnight, month-end, year-end and leap-day each gave 122 examples, 0 failures (verifier, registrations, spots and hotwire_native specs). The card adds no dated records.
- Each criterion's mutation (`.presence` on each side, the naive switch, both layouts) was killed by a named example. The local mutations were reverted with `git checkout HEAD -- app/` and the tree is clean. Neither the verifier nor the layouts is a `config/mutation.yml` subject.
- CI on 0d1ec915: `CI gate` success; Tests accompany code, Playwright e2e (sign-up journeys under the new switch), Production boot, Runtime smoke and RSpec all success. I did not run Playwright locally (the Chromium build is missing in this sandbox), so I relied on CI's run.
- `bin/verify --fast` found app map OK and no rubocop offenses (44 files) on the changed-file specs. Its spec run reported 2 failures in `spec/tasks/db_integrity_preflight_spec.rb`, caused by my overlapping `bin/spec-for` run on the same test DB. Rerun alone: 10 examples, 0 failures.
- `bin/spec-for --no-system <card's 11 files>`, run on its own: 3221 examples, 0 failures, 63 pending.
- Releaser's pre-merge check (live landing page shows the widget and the Cloudflare script) still applies. QA did not do it.

Verdict: pass

## Risk
- History: round 1 (this one), 2026-12-22, head 0d1ec915.

Verdict: auto_merge

- Scored against `origin/claude/test-batch-2026-12-22` (7eb2772a), the card's own diff: tier medium, 31 structural points (ios_contract +10 `app/views/layouts/application.html+app.erb`, config +15 `config/environments/test.rb`, size +6), 11 files, 230 lines. `bin/risk-score` exit 0; JSON in `/home/user/wt/S2F-139/tmp/risk-S2F-139.json`.
- Against `origin/main` (ffd1bca8, PR 411 not yet merged, so the batch is included): also auto_merge, tier high, 50 points.
- Changed-line coverage: 100% (3/3 in `app/services/turnstile_verifier.rb`); medium needs 90% (high 95%). Views and `config/` are not counted by the script; request specs cover both layouts' changed lines.
- Local run: the card's 6 spec files, 145 examples, 0 failures. The full suite and system specs were not rerun here; they rest on CI for this head (RSpec non-system and system, Playwright e2e: success).
- CI: `CI gate` success on 0d1ec915; no failed check run.
- Gaps: none.
- Hard stops: none. `secrets`: no credentials, key or `.env` file in the diff and no key-pattern hit; the spec values are placeholders. `gate_integrity`: `config/environments/test.rb`, the layouts, the verifier and `docs/env_vars.yml` are not on the gate list, and no test is disabled, focused or deleted. The new `config.x.turnstile_disabled` is set only in `test.rb`; `configured?` treats only an explicit `true` as off.
- Other checks: the script does not request a visual review, but the gate table (`docs/agent_workflow.md` step 6) requires `visual-reviewer` because the diff touches `app/views`; there is no `## Visual` section yet. The layout change is only the Maps key expression, so no visible difference is expected.
- Before merge: PR 414's base on GitHub is `main`, so merge it only after PR 411. The judge's live landing-page check (Turnstile widget and Cloudflare script present) still applies; not done here.

## Visual
- 2026-12-22: pass. PR 414 head 0d1ec915 compared with batch base origin/claude/test-batch-2026-12-22 at 7eb2772a.
- Pages: guest `/` (landing with the sign-up card), `/discover`; angler `/feed?seed=1&at=1767225600`, `/feed?type=public_spots` (extra), `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`; admin `/admin`. Viewports: desktop (Desktop Chrome) and mobile (Pixel 7). 22 screenshots.
- Setup: one scratch dev DB `spot2fish_visual_s2f_139` (seeded on the base, then migrated on the head), port 3139, worktree `/home/user/wt/S2F-139-visual`.
- Differences: none. Both comparison runs on the head passed 22/22 against the base (threshold maxDiffPixelRatio 0.01). No flaky diffs.
- Maps tag check (curl, signed in, `GET /spots`): `key=` is empty on both base and head. Dev has no `GOOGLE_KEY` env or credential, so the tag renders the same way on both.
- Branch screenshots reviewed (mobile `/`, desktop `/spots`): sign-up card, Material buttons, tabs and spot cards are intact. No overlap, clipping or horizontal scroll.
- Limitation: the sandbox blocks maps.gstatic.com and tile.openstreetmap.org, so map areas are blank on both runs (Leaflet and iframes are masked anyway). This check cannot show a Maps or Turnstile widget actually rendering with a credential key. Request specs cover that (AC 3 and AC 5).
- Native app layout (`application.html+app.erb`, Turbo Native UA) is not covered by this Playwright config; its one-expression change is covered by `spec/requests/hotwire_native_spec.rb`.
- Verdict: pass

## Conflicts

- 2026-12-22: merged origin/main (7d1dca60, includes batch PR 411) into card/S2F-139-blank-env-falls-back-to-credentials with a normal merge commit. Conflicted files: none (git merged cleanly; 0 hunks resolved by hand). Main side: PR 411 (test batch), already merged into this branch before; this side: blank Turnstile/Maps env falls back to credentials. Card specs: turnstile_verifier, registrations, test_environment, spots, hotwire_native specs 131 examples, 0 failures. `bin/verify --fast`: pass. Pushed.
- Catch-up: clean (old base 7eb2772a, old head 0d1ec915, new main 7d1dca60, new head 502602f1).
- Verdict: resolved
