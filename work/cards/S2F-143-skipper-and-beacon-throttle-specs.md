---
id: S2F-143
title: Skipper's network rate limits (and every other Rack::Attack throttle) are proved by a spec, and a new throttle cannot ship without one
status: released 
idea: I-104             # the work/ideas.md entry this came from
branch: card/S2F-143-skipper-and-beacon-throttle-specs
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # invisible health work: specs only
hard_stop: []           # no limit, cap or rack_attack.rb edit (that would be billing); Azure is stubbed, no spend
overlaps: [S2F-127]     # docs/app_map.yml (one specs: line under skipper); spec files edited here: geocode_throttle, login_throttle, signup_throttle, account_email_throttle, unsubscribe_throttle, trip_forecast_throttle, readiness, reports_limit, blog
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, skipper-ai]  # .claude/skills to load, e.g. [feed, spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 399
---

## Why
`config/initializers/rack_attack.rb` is the first line of Skipper spend defence: `ai/ip` (15 POSTs
an hour per address) and `ai/global` (60 POSTs a minute across everyone, "so a distributed flood
can't run up the Azure bill") stop bursts before `AiController`'s daily caps or Azure ever see them.
No spec sends a 16th or 61st Skipper request, so changing `AI_PATH_PREFIX`, `ai_request?` or a limit
would keep CI green, while the initializer still reports 100% line coverage. The same is true of
`blog_views/ip` (30 beacons a minute, on main at `:95`) and `geocode/global` (60 a minute; only a
comment in `geocode_throttle_spec.rb` mentions it). Nothing stops the next throttle from shipping
untested either.

Evidence: work/ideas.md I-104 (judge 2026-12-22, score 4.1), `config/initializers/rack_attack.rb`
on origin/main 5382eb65 (18 throttles), `spec/requests/geocode_throttle_spec.rb`,
`spec/support/throttle_window.rb`, `spec/requests/ai_spend_limits_spec.rb` (Azure WebMock pattern).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

Network-level throttles answer before any page renders, so there is no Playwright level: request
specs prove each refusal and the guard spec proves the rule.

1. One address can send 15 Skipper POSTs in an hour; the 16th gets the throttle's plain-text 429 from
   `ai/ip` (not the app's own cap answer) and makes no Azure request. Spellings
   `/ai/fishing_guide.json` and `/ai/fishing_guide/` count against the same limit.
   Verify: integration: `spec/requests/ai_throttle_spec.rb` "lets 15 Skipper requests from one address through, then 429s the 16th before the app or Azure" · "counts .json and trailing-slash spellings against the same per-address limit"
2. Opening Skipper (GET `/ai/fishing_guide`) is not counted: after 16 GETs from one address, a POST
   from it is not throttled.
   Verify: integration: `spec/requests/ai_throttle_spec.rb` "does not count opening the chat"
3. 60 Skipper POSTs in one minute from 60 different addresses get through; the 61st, from yet
   another address, gets a 429 from the `ai/global` throttle with no Azure request and no
   `ThrottleLog` row.
   Verify: integration: `spec/requests/ai_throttle_spec.rb` "lets 60 Skipper requests a minute through across many addresses, then 429s the 61st"
4. One address can send 30 blog view beacons in a minute; the 31st gets a 429 from `blog_views/ip`
   and stores no `BlogPageView`.
   Verify: integration: `spec/requests/blog_spec.rb` (describe "view counts") "429s the 31st beacon in a minute from one address and stores nothing"
5. 60 public-spot location searches in a minute from different addresses get through; the 61st
   gets a 429 from `geocode/global`.
   Verify: integration: `spec/requests/geocode_throttle_spec.rb` "429s the 61st location search in a minute across many addresses"
6. Every throttle name `Rack::Attack.throttles` defines appears, quoted, in at least one spec file
   other than the guard itself; the guard fails naming each missing throttle, and passes on this
   branch for all 18.
   Verify: unit: `spec/config/rack_attack_throttles_spec.rb` "names every Rack::Attack throttle in some spec" · "reports a throttle no spec names"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- **No limit or matcher changes.** `config/initializers/rack_attack.rb`, `AiController` and its cap
  constants, `AzureService` and `docs/azure_cost_controls.md` are not edited. Any change there is
  hard_stop [billing]: stop and record it in `## Dev`.
- **Azure is stubbed at the HTTP boundary** exactly as `spec/requests/ai_spend_limits_spec.rb` does
  (WebMock enabled with `disable_net_connect!(allow_localhost: true)`, `ENV.fetch('azure_url')` /
  `('azure_api_key')` stubbed to a `*.example.test` URL and a dummy key, Turnstile's
  `VERIFY_URL` stubbed to success). "No Azure request" is `expect(a_request(:post, azure_url)).not_to
  have_been_made` across the throttled request (or a request counter like that spec's
  `azure_requests`). No real AI call, no spend.
- **Counting store and clock:** swap `Rack::Attack.cache.store` for an
  `ActiveSupport::Cache::MemoryStore` in an `around` block and restore it, and `include_context 'at
  the start of a throttle window'` (`spec/support/throttle_window.rb`) in every new example group,
  so a burst never straddles a window.
- **Which caller:** criterion 1 and 2 use one signed-in member (EULA accepted, own chat,
  `chat_id` param) from the default address, with the Turbo Stream `Accept` header. The app's own
  10-a-day cap answers requests 11-15 normally (no 429); that is expected and is why the 429 is
  identified by the throttle, not by the status alone. Criterion 3 uses guests, one per address,
  set with `env: { 'REMOTE_ADDR' => '10.9.x.y' }` (one request each, so neither `ai/ip` nor the
  guest cap of 3 trips).
- **Identify the throttle, not just the 429:** assert `request.env['rack.attack.matched']` equals
  the throttle name (`'ai/ip'`, `'ai/global'`, `'blog_views/ip'`, `'geocode/global'`) on the
  refused request. If that key is not readable from a request spec, assert the responder's text
  ("Skipper needs a breather") and put the throttle name in the example's description instead.
- **"Never reaches the app"**: in criterion 1 the plain-text responder body plus `rack.attack.matched`
  prove it (the member is already over the app's daily cap there, so a `ThrottleLog` count would
  prove nothing). In criterion 3 use `expect { <61st request> }.not_to change(ThrottleLog, :count)`
  and also check that one of the 60 earlier guest requests did add a row, so the assertion is not
  vacuous.
- **The guard (`spec/config/rack_attack_throttles_spec.rb`):** reads `Rack::Attack.throttles.keys`
  (never a hard-coded list), scans `spec/**/*_spec.rb` except its own file for each name as a
  quoted literal (`'name'` or `"name"`), and fails with one message listing every missing name.
  It also asserts the key list is non-empty and includes `ai/ip` (so an initializer that failed to
  load cannot pass vacuously). The "reports a throttle no spec names" example feeds the scanning
  method a made-up name and expects it back as missing. This mirrors `e2e/route_coverage.yml` for
  pages.
- **Making the guard pass for existing throttles:** each existing 429 example adds the
  `rack.attack.matched` assertion with its throttle name (or, on the fallback above, the name in
  its description). That covers `logins/ip`, `logins/email`, `registrations/ip`,
  `password_resets/ip`, `password_resets/email`, `confirmations/ip`, `confirmations/email`,
  `unsubscribes/ip`, `readiness/ip`, `reports/ip`, `geocode/ip`, `trip_forecast/user`,
  `trip_forecast/global` in their current spec files. `smoke_hooks/ip` is already named in
  `spec/requests/smoke_signup_spec.rb`. No existing example is weakened, renamed beyond adding the
  name, or deleted.
- `blog_views/ip` is on main (`rack_attack.rb:95`), so criterion 4 stays. Beacons are sent with the
  browser `User-Agent` the "view counts" group already uses, so each one reaches the counter.

- Judge: adding the `rack.attack.matched` assertion (or the name in the description) to the existing 429 examples in about 8 spec files is in scope: criterion 6 needs it, every edit only strengthens an example, nothing is deleted, renamed beyond the name or weakened, and no other open card edits those files. Any edit there beyond that is out of scope.
- Judge: the throttle-name guard is a new spec, not a change to a loop gate (spec/config/ is not a gate_integrity path), so no hard stop. This card does not add the rule to docs/engineering_principles.md (gate_integrity); the guard's failure message states the rule itself, and the orchestrator may file the doc line for Scott.
- Judge: no floor.rb or config/mutation.yml change here, so no merge-order dependency on S2F-127/142/144/145; the docs/app_map.yml skipper line is the only shared file (catch-up).

## Out of scope
- Any change to a throttle limit, period, matcher (`ai_request?` keeps `req.path`; switching it to
  `route_path` would be its own card), `AI_PATH_PREFIX`, AiController caps, Azure budgets.
- Throttles added by other open cards after main 5382eb65: they inherit the guard, and whichever card
  merges second names its throttle in a spec.
- `.github/`, `bin/verify`, `.claude/`, `config/mutation.yml`, `spec/coverage/floor.rb`.

## Notes for the developer
- New files: `spec/requests/ai_throttle_spec.rb` (add to the `skipper` feature's `specs:` in
  `docs/app_map.yml`) and `spec/config/rack_attack_throttles_spec.rb` (already covered by the
  `platform` feature's `spec/config/**` glob). Run `bin/app-map --check`.
- `POST /ai/fishing_guide` -> `ai#chat_completions` needs the Turbo Stream format
  (`require_turbo_stream`); `.json` and trailing-slash spellings are still counted by Rack::Attack
  because `ai_request?` matches the raw path prefix, whatever the app answers (406 or 404).
- Examples that send 60+ requests are slowish; keep them to one burst each. Prosopite runs on these
  requests: if the guest or member path trips it, that is a real N+1 to record, not to allowlist.
- Invariants: Skipper prompt caps (unchanged and not exercised beyond what the burst needs),
  `ensure_eula!` (the member in criteria 1-2 has accepted the EULA, otherwise the app redirects and
  the burst no longer exercises Skipper), N+1 (prosopite).
- Scott's planned blog post "Test everything, even your app configurations" can cite the guard as
  an example once merged; the loop does not draft it.

## Log
- 2026-12-22 refiner: created from I-104 (judge 2026-12-22 picked, health 2 of 4); code read on origin/main 5382eb65; `blog_views/ip` confirmed on main so its example stays; id S2F-143 checked free in work/cards, origin/main and all branches.
- 2026-12-22 judge: approve (gate 1): 6 observable criteria, Verify in spec/requests/ai_throttle_spec.rb, blog_spec.rb, geocode_throttle_spec.rb, spec/config/rack_attack_throttles_spec.rb; Azure stubbed, no rack_attack.rb/AiController edit (else billing)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/399 (branch `card/S2F-143-skipper-and-beacon-throttle-specs`, head a5b547b8, cut from origin/main 5382eb65)
- Quick checks (2026-12-22, all pass): `bin/verify --fast`, `bin/lint`, `bin/test-hygiene`, `bin/app-map --check`, `bin/rubocop` on changed files (no offenses), `bin/tests-accompany-code --base origin/main` ("No behaviour change in app/ or lib/"). The 13 touched spec files plus `spec/redis/rack_attack_spec.rb`, `forwarded_header_throttle_spec.rb` and `smoke_signup_spec.rb`: 120 examples, 0 failures. Changed specs under `SPEC_CLOCK` utc-midnight / month-end / year-end / leap-day: 78 examples, 0 failures each.
- CI gate on a5b547b8: green (completed success 2026-12-22 03:54 UTC; RSpec system + non-system, Playwright e2e, Redis, storage, runtime smoke all success; the mutation workflow does not apply, since no subject was touched).
- Hard stop check: `config/initializers/rack_attack.rb`, `AiController`, `AzureService` and `docs/azure_cost_controls.md` are not touched (`git diff --stat origin/main` lists only spec files and `docs/app_map.yml`). Azure is faked through WebMock, so there is no spend.
- Red first:
  - `bin/rspec spec/config/rack_attack_throttles_spec.rb` (commit e7832f65, on main): `Rack::Attack throttles that no spec names: readiness/ip, blog_views/ip, ai/ip, ai/global, geocode/ip, geocode/global, registrations/ip, logins/email, reports/ip, unsubscribes/ip, password_resets/ip, password_resets/email, confirmations/ip, confirmations/email, trip_forecast/user, trip_forecast/global.`
  - Criteria 1-5 describe behaviour that already exists, so this red evidence comes from loosening one throttle in memory only. A `-r` support file outside the repo (`/tmp/s2f143/loosen.rb`, `count_gets.rb`, `exact_path.rb`) changes the loaded throttle object. The initializer is not edited.
  - `LOOSEN=ai/ip bin/rspec -r /tmp/s2f143/loosen.rb spec/requests/ai_throttle_spec.rb` (limit 15 -> 16): "lets 15 ... then 429s the 16th" and "counts .json and trailing-slash spellings" fail with `expect(response).to have_http_status(:too_many_requests)`.
  - `bin/rspec -r /tmp/s2f143/exact_path.rb spec/requests/ai_throttle_spec.rb` (ai/ip matches only the exact `/ai/fishing_guide`): "counts .json and trailing-slash spellings" fails with `expected ... too_many_requests`.
  - `bin/rspec -r /tmp/s2f143/count_gets.rb spec/requests/ai_throttle_spec.rb` (ai/ip also counts GETs): "does not count opening the chat" fails with `expect(response).to have_http_status(:ok)`.
  - `LOOSEN=ai/global ...ai_throttle_spec.rb` (60 -> 61): "lets 60 Skipper requests a minute through ... 429s the 61st" fails.
  - `LOOSEN=blog_views/ip ...blog_spec.rb` (30 -> 31): "429s the 31st beacon ... stores nothing" fails with `expect { post(blog_views_path, headers:) }.not_to change(BlogPageView, :count)`.
  - `LOOSEN=geocode/global ...geocode_throttle_spec.rb` (60 -> 61): "429s the 61st location search ..." fails with `expect(response).to have_http_status(:too_many_requests)`.
- bin/e2e: not applicable. Network throttles answer before any page renders (card: no Playwright level), and there is no new route.
- Files: new `spec/requests/ai_throttle_spec.rb`, `spec/config/rack_attack_throttles_spec.rb`. Edited: `spec/requests/blog_spec.rb` and `geocode_throttle_spec.rb` (new example plus a name on the existing geocode/ip 429s), `login_throttle_spec.rb`, `signup_throttle_spec.rb`, `account_email_throttle_spec.rb`, `unsubscribe_throttle_spec.rb`, `readiness_spec.rb`, `reports_limit_spec.rb`, `trip_forecast_throttle_spec.rb` (one added `rack.attack.matched` line after each Rack::Attack 429), `docs/app_map.yml` (skipper specs line).
- For the reviewer:
  - `request.env['rack.attack.matched']` can be read from a request spec (checked on readiness/ip before writing anything), so the card's fallback was not needed.
  - In `reports_limit_spec.rb`, the per-account 429 example (the app's own cap, not Rack::Attack) is left without a matched assertion on purpose.
  - In `account_email_throttle_spec.rb` the shared examples take the throttle name from `let(:ip_throttle) { 'password_resets/ip' }` and similar, so each name still appears as a quoted literal for the guard.
  - `ai_throttle_spec.rb` defines `not_change` locally, the same way `photo_uploads_spec.rb` does. WebMock's RSpec matchers (`a_request ... have_been_made`) are not loaded in this suite, so "no Azure request" is a request counter, as in `ai_spend_limits_spec.rb`.
  - No prosopite trips on the member, guest or feed bursts.
- Seed 19454 risk-run failure (2026-12-22; `skipper_answer_failures_spec.rb:90` "counts nothing when Azure answers", `expect(sentry_events).to be_empty`): this PR does not cause it, and it is not fixed here. It reproduces on origin/main 5382eb65 with the same seed and the same failure (worktree `/home/user/wt/main-5382eb65`, log `tmp/rspec-main-19454.log`). `--bisect` on main reduced it to one culprit: `rspec ./spec/redis/readiness_spec.rb[1:3] ./spec/requests/skipper_answer_failures_spec.rb[1:3] --seed 19454` fails on main and on this branch. Cause: `Rack::Attack.cache` is created lazily, and its store comes from `Rails.cache` on the first request of the process. When readiness "answers 503 naming both when Redis is down, through the endpoint" makes that first request, `Rails.cache` is stubbed to a Redis store on a closed port, and Rack::Attack keeps that store for the rest of the run. A debug hook showed `Rack::Attack.cache.store` is still the `RedisCacheStoreProxy` from that example when the Skipper spec runs. The Skipper POST then hits the dead Redis through the ai throttles. `CacheErrorReporter.call` is no longer stubbed there, so it sends a Sentry warning. It only shows up when that readiness example is the first request in the process, which is why it passes alone and passes in CI. None of the PR's spec files take part. Left for a health idea. Head unchanged (dd2f0911), nothing pushed.

## Review
Round 1 (2026-12-22, code-reviewer): diff `git diff 5382eb65 a5b547b8` (merge-base = main 5382eb65), PR 399, CI gate on a5b547b8: completed/success.

Verdict: approve

Findings: none blocking.

Checked:
- Hard stop: the diff touches only `spec/` and one `docs/app_map.yml` line (skipper `specs:` gets `spec/requests/ai_throttle_spec.rb`). `config/initializers/rack_attack.rb`, `AiController`, `AzureService` and `docs/azure_cost_controls.md` are unchanged, so no limit or matcher changes and no billing stop. Azure is faked with WebMock at the HTTP boundary (`*.example.test`, dummy key, Turnstile stubbed). There is no real call.
- Rack::Attack state isolation: every new group (`ai_throttle_spec.rb`, the blog "with Rack::Attack counting" context) swaps in its own `ActiveSupport::Cache::MemoryStore` and restores it in `ensure`. The new geocode/global context inherits the file's existing per-example store. Each new group also includes `'at the start of a throttle window'`.
- Nothing weakened: the spec diff has zero removed lines. Every edit to an existing spec adds one `expect(request.env['rack.attack.matched']).to eq('<name>')` after an existing 429 assertion. The 13 names match the card's list, and `smoke_hooks/ip` was already named in `smoke_signup_spec.rb:311`.
- Criteria 1-6 each have the named example. The refusals are identified by throttle name, so a cap answer cannot pass for them. "No Azure request" and "no ThrottleLog" are not vacuous: request 60 is shown to log a row, and the 30 beacons are followed by an index beacon that would have stored a row. In the guard, `Rack::Attack.throttles.keys` is read live and must include `ai/ip`, and it is unit-tested with a made-up name.
- Test-driven: e7832f65 (the failing guard) comes before ea435cc5 and a5b547b8. Criteria 1-5 pin behaviour that already exists. `## Dev` gives Red-first evidence for each one by loosening the loaded throttle in memory (limit +1, exact-path matcher, counting GETs), without editing the initializer. There is no e2e level, which the card justifies: network throttles answer before any page renders, and there is no new route.
- Untrusted input / CI: there is no new host, env read beyond the stubbed `ENV.fetch`, route or surface. `.github/`, `script/ci/` and `bin/ci-*` are untouched.

Optional:
- `spec/requests/ai_throttle_spec.rb:15` `RSpec::Matchers.define_negated_matcher :not_change, :change` registers the matcher globally from inside a describe block (the same pattern as `photo_uploads_spec.rb`). A single definition in `spec/support` would avoid the duplication.
- `spec/config/rack_attack_throttles_spec.rb`: a quoted name anywhere satisfies the guard, including a comment or a `throttles.fetch` (as for `smoke_hooks/ip`). This is acceptable under the card's design. Tightening it to the `rack.attack.matched` form would be a later card.

Review-only principles: 1 ok (no coordinates; the 10.9.x.y test addresses only) · 2 n/a · 3 ok (no disabled checks added) · 4 n/a (no new AzureService path; Azure stubbed) · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (each new example red-proven by in-memory loosening; stubs replace only Azure/Turnstile, not the throttle under test) · 10 n/a · 11 n/a (no UI) · 12 ok

## QA
History: round 1 (2026-12-22, qa): pass on dd2f0911.

Worktree `/home/user/wt/S2F-143`, branch head a5b547b8 at start. QA pushed one test-only commit, **dd2f0911** ("QA: ai/ip ignores a made-up Forwarded address per request"), so the orchestrator should re-score risk on the new head. CI gate on dd2f0911: completed/success, all 22 checks ran (RSpec system + non-system, Playwright, runtime smoke, Redis, storage, Tests accompany code).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | 16th Skipper POST from one address -> plain-text 429 from `ai/ip`, no Azure; `.json` / trailing-slash share the counter | pass | `ai_throttle_spec.rb` "lets 15 ... 429s the 16th ..." and "counts .json and trailing-slash spellings ..." green. In-memory mutants (outside the repo, `-r /tmp/qa143/*.rb`): limit 15->16 fails both; exact-path matcher fails the spellings example. **Live**: production-mode Puma (scratch DB, Redis db 13, `azure_url` = local stub on 127.0.0.1:30431, no master key). A session-backed guest sent 16 POSTs from one forwarded address: 1-3 hit the stub (3 logged calls), 4-15 got the app's guest-cap answer (200 turbo-stream), the 16th got `429 text/plain` "Skipper needs a breather" with 0 stub calls. Afterwards `.json` and `/` spellings got 429, GET 200, and a POST from another address reached the app (422 CSRF, not 429). |
| 2 | GETs are not counted | pass | "does not count opening the chat" green. The in-memory "ai/ip counts GETs" mutant fails it. Live: GET after the throttle tripped returned 200. |
| 3 | 61st POST across 60 addresses -> 429 `ai/global`, no Azure, no ThrottleLog | pass | "lets 60 Skipper requests a minute ... 429s the 61st" green. Limit 60->61 mutant fails it. Not vacuous: asserts 60 ThrottleLog rows and 60 Azure calls before the 61st. |
| 4 | 31st blog beacon -> 429 `blog_views/ip`, no BlogPageView | pass | `blog_spec.rb` "429s the 31st beacon ..." green. Limit 30->31 mutant fails it. Not vacuous: the 31st targets the uncounted index. |
| 5 | 61st location search across addresses -> 429 `geocode/global` | pass | `geocode_throttle_spec.rb` "429s the 61st location search ..." green. Limit 60->61 mutant fails it. |
| 6 | Guard names every throttle; fails naming the missing one | pass | `rack_attack_throttles_spec.rb` both examples green (18 names). Adding `qa/new-throttle` in memory (`-r /tmp/qa143/add_throttle.rb`) fails it with "Rack::Attack throttles that no spec names: qa/new-throttle." Clearing all throttles in memory fails the `include('ai/ip')` check, so an initializer that failed to load cannot pass. |

Added by QA (dd2f0911): `spec/requests/ai_throttle_spec.rb` "counts a client that makes up a new Forwarded address per request against its real address". 15 POSTs, each with a fresh `Forwarded: for=`, then the 16th gets 429 `ai/ip` and no Azure call. Proven to fail only on the double fault (`Rack::Request.forwarded_priority` restored to Rack's default **and** `ai/ip` keyed on `req.ip`). Either fault alone is already blocked by `config/initializers/forwarded_headers.rb` / `client_ip`, and the login cases are in `forwarded_header_throttle_spec.rb`. This example is a Skipper-specific second guard on the spend path.

Flakiness / clock: the 15 throttle-related spec files (144 examples) ran 4x with `--order random`: 0 failures. `bin/flake-detect rspec --runs 3` over the new/edited throttle specs: stable. The 11 changed spec files under `SPEC_CLOCK` utc-midnight / month-end / year-end / leap-day: 78/78 each. The new example was also run under all four clocks and with flake-detect x3. Each group swaps in its own MemoryStore and restores it in `ensure`, so nothing is shared through Redis.

Gates: no file in `config/mutation.yml` touched (mutation workflow n/a); Tests accompany code green; no app/lib lines changed (changed-lines coverage n/a). Ran locally: `bin/verify --fast` (pass), `bin/spec-for --no-system` (3899 examples, 0 failures, 63 env-gated pending), `bin/rubocop` + `bin/test-hygiene` on the edited spec (clean). Full `bin/verify` not run (CI gate is the full run).

Notes (non-blocking):
- Criterion 1's "no Azure request" holds trivially in the spec, because the member is already past the app's 10/day cap by request 16 (USER_PROMPT_LIMIT 10 < 15), as the card's design acknowledges. The throttle name plus plain-text body are the real proof. The live run shows the same with a reachable stub.
- The guard accepts a quoted name anywhere, comments included (also raised in review). A possible later card could tighten it to the `rack.attack.matched` form.
- Rack::Attack is disabled in development (`self.enabled = false`), so `bin/dev` cannot show these throttles. A manual check needs a production-mode boot, as done here.

Verdict: pass

## Risk
History: round 1 (2026-12-22, risk-scorer): red/low on dd2f0911 (one local spec failure).

- Verdict: red
- Head dd2f0911dc3dd184817846b46f1b41be02501c76, base origin/main 5382eb65.
- Why red: the local run `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (seed 19454) ended with 5628 examples, 1 failure, 63 pending. System specs were excluded (cloud session); CI's `RSpec (system)` covers them.
  - `spec/requests/skipper_answer_failures_spec.rb:90` "counts nothing when Azure answers": line 98 `expect(sentry_events).to be_empty` got a `Sentry::ErrorEvent`. The log truncates the event, so its source is not identified.
  - The PR does not edit that file. Run alone it passes (7 examples, 0 failures, seed 9835). This points to order dependence or a flake, but neither is established, and an interaction with the PR's new specs is not ruled out. The full run was not repeated.
  - Reproduce: `bundle exec rspec --exclude-pattern 'spec/system/**/*_spec.rb' --seed 19454` (add `--bisect` to find the smallest failing set).
- CI on dd2f0911: `CI gate` completed/success; no failed check runs.
- `bin/risk-score` alone: auto_merge (exit 0). Tier low, 6 structural points (size +6), 12 files, 290 lines.
- Changed-line coverage: 100% (0/0, no app/ or lib/ lines changed); tier needs 80%.
- Gaps: none.
- Hard stops: none. The diff is `spec/` plus one line in `docs/app_map.yml`.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 399), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- The card's own `## Risk` (head dd2f0911) reads red for an order-dependent spec failure also reproduced on main (I-120; see work/decisions.md). The verdict relied on here is the batch one for aca31fe9 (auto_merge/medium, full non-system suite 0 failures).
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
