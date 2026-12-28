---
id: S2F-177
title: "The app's JSON log and Sentry messages carry no working shared-catch link"
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-177             # feature I-021
branch: card/S2F-177-no-share-token-in-the-log
depends_on: [S2F-175]   # its Sentry patterns move to the shared file
touches_schema: false
ios: false
flag: catch_share_link  # existing flag, at admins; the filter itself is always on, and this card moves no stage
hard_stop: []
overlaps: [S2F-176]     # docs/app_map.yml, different block
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: https://github.com/scottmascio2115/spot2fish_v7/pull/481
---

## Why
Whoever holds a shared catch's token can open that catch. S2F-175 keeps it out of Sentry; the app's JSON log still gets it (I-177). Only people with log access see it, but it should be closed before members can share.

This does not make `heroku logs` clean: Heroku's router log still has the token of every visit, whatever this card does. Puma's own error lines and `LOG_FORMAT=plain` can also still carry one (Out of scope).

Checked 2026-12-27 on PR 480's head, in a production-mode boot with a signed token:

| Written by | Token in the log today |
|---|---|
| JSON request lines (`path`) | no, at right and altered addresses |
| JSON `RoutingError` lines (`/c/<token>/more`, `/<token>`, `/%63/<token>`, `/c%252F<token>`) | yes |
| JSON: exception messages, hash entries, arguments of a job outside `ApplicationJob`, `request_id` when the client sends the token as `X-Request-Id`, the Sentry SDK's own lines | yes |
| `LOG_FORMAT=plain`: all of these, and "Started GET" even for a right address | yes |
| Puma's error output, tested with a bare Puma: a malformed request, or an error that escapes the app | yes, in the path and the error message |

## Acceptance criteria
"Token" below means as `CatchShare.token_for` writes it, its two dashes plain or as `%2D`.

1. In the JSON log, no line contains the token, for the page, the photo, and the altered addresses in the table. The 404 line still names the error class, and every line is still valid JSON.
   Verify: integration: `spec/requests/structured_log_spec.rb` "keeps a shared catch token out, at right and altered addresses" (new, fails before)
2. Any other JSON line is clean too: a message, an exception with its backtrace, job arguments and job errors, nested hash and array values, `request_id`. The error class and backtrace stay readable, and a line with neither a token nor a `/c/` address is unchanged.
   Verify: unit: `spec/lib/structured_log_spec.rb` "keeps a shared catch token out of every field" (new, fails before), "leaves a line without a token alone" (new, guard)
3. `Sentry.capture_message` text, tags and extra (nested values too) are sent without the token. Everything S2F-175 filters still is, with the same `[Filtered]`.
   Verify: integration: `spec/sentry/request_reporting_spec.rb` "sends no shared catch token in a message, tag or extra" (new, fails before) · unit: `spec/initializers/sentry_spec.rb`, existing examples unchanged
4. The filter never raises. Invalid UTF-8 is cleaned and filtered; text it can't process (UTF-16) becomes the mark, never the original.
   Verify: unit: `spec/lib/share_link_filter_spec.rb` "never raises and never returns text it could not check" (new)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- **One definition:** new `lib/share_link_filter.rb`, module `ShareLinkFilter`, plain Ruby with no Rails needed. It holds S2F-175's two patterns, moved unchanged from `config/initializers/sentry.rb` with their comments, and two methods: `text(string, mark)`, and `deep(value, mark)` for strings inside hashes and arrays (other values returned as they are). Load it with `require_relative` where the app isn't booted yet, as `structured_log.rb` is. One line of its comment names `CatchShare.token_for` as the source of the token's shape.
- **Sentry:** `filter_link` becomes a call to it with `[Filtered]`; the log uses `[FILTERED]`. Add `message`, `tags` and `extra` to `scrub_event`, skipping what an event doesn't have.
- **JSON log:** filter in `StructuredLog::Formatter#call`, on the merged entry (context included) just before `JSON.generate`. Never on the generated line: the patterns would eat its quotes and braces. A hash value that is neither string, hash, array, number, boolean, nil, symbol nor time is converted with `to_s` first, which is what `JSON.generate` writes today; not with `StructuredLog.text`, which uses `inspect`. The 10,000-character cut stays as it is, on plain messages only, and runs before the filter.
- **Cost:** two `gsub`s per string, nothing else: no query, no signature check, no `CatchShare` call. A prototype took about 2 µs for a short line, 40 µs for a 10,000-character backtrace, and under 1 ms for the worst 10,000 characters tried. No timing test; the reviewer measures again.
- Accepted: after `/c/` everything up to the next space, `?` or `#` goes, and elsewhere the whole word around the token goes, so a line can lose `/photo`, a quote or a bracket. `route` still tells page from photo.
- Accepted limit, as the judge ruled for S2F-175: outside `/c/`, a token with its dashes double-encoded or its signature percent-encoded is not caught.
- **Router log:** add a short paragraph to "Logs" in `docs/operations.md`. Heroku's router writes full paths before the app sees the request, so the app can't filter them. The repository does not record whether a log drain exists. Someone with Heroku access checks before `catch_share_link` goes past admins:
  1. `heroku drains -a <app>`: is any drain listed? Its address can hold a password, so never paste the output.
  2. `heroku addons -a <app>`: is any logging add-on listed?
  3. If either is: who can read it, and how long does it keep lines?
  4. Who has access to the Heroku app, and so to `heroku logs`?

  The paragraph also says: the answers go to Scott with the question whether members get `catch_share_link`; this card being released does not answer them. Agents do not run these commands.
- **Plain format warning:** at the `LOG_FORMAT=plain` line in `docs/operations.md`, add one sentence: plain lines can carry share tokens and client addresses, so use it only as long as needed.

## Judge rulings
Gate 1, round 1, 2026-12-27: **revise**. The idea is right and the JSON and Sentry parts are ready. The card is too big for what it closes. Fix these; no other change is needed.

1. **Leave Puma out.** Drop criterion 4, the Puma design line, `config/puma.rb` and `puma_config_spec.rb`. It would patch a private part of a gem, to be rechecked at every Puma upgrade, for lines that a normal share visit never causes. Heroku's router writes the full path of every ordinary visit to the same `heroku logs`, so the same people see more tokens there. Say so under Out of scope: "Puma's own error lines (a malformed request, an error that escapes the app) can still carry a token."
2. **Leave `LOG_FORMAT=plain` out.** Drop criterion 2, the plain-log design line, `production.rb` and `production_environment_spec.rb`. It is a rollback lever, not how production is meant to run, and it already gives up the JSON log's other protections (client addresses, for one). Instead `docs/operations.md`, at the `LOG_FORMAT=plain` line, says that plain lines can carry share tokens and client addresses, so use it only as long as needed.
3. **Say what is left.** The title and Why must not promise a clean log. Title: "The app's JSON log and Sentry messages carry no working shared-catch link". Add to Why: the router log still has the token of every visit, whatever this card does.
4. **The router check is the bigger half.** Keep the paragraph and its four questions. Add that the answers go to Scott with the question whether members get `catch_share_link`; this card being released does not answer them. Agents do not run those commands.
5. **Values that are not strings:** convert them with `to_s`, not `StructuredLog.text`. `text` uses `inspect`, so a URI logged today as `http://x/c/1` would become `#<URI::HTTP http://x/c/1>`, against criterion 3's "unchanged". `JSON.generate` writes `to_s` today (checked with this app's gems). Apply the 10,000-character cut to these and to strings inside a hash only if the refiner names it in criterion 3; today only plain messages are cut.

Settled, keep as written:
- **One filter in `lib/share_link_filter.rb` is the right home.** The log formatter loads before the app and Sentry's initializer needs the same patterns, so `CatchShare` can't hold them; two copies would drift. Add one line to the file's comment naming `CatchShare.token_for` as the source of the token's shape. Passing the mark in is fine: both marks are pinned by existing specs.
- **Filtering every JSON line is safe for debugging.** It runs per value, so other fields (`status`, `route`, `request_id`, error class) are untouched. What can be lost is the text joined to a `/c/` address without a space: the closing quote of a `RoutingError`, the rest of compact JSON inside a message, or a file name and line number in a backtrace under a folder named `c`. I found no such Ruby file in the app or the installed gems. The mark shows that something was removed. Do not limit the filter to `RoutingError`: exception messages carry the same address.
- `Sentry.capture_message` text, tags and extra stay in: a few lines in the same hook, though nothing puts an address there today.
- No hard stop, and no flag for the filter: nothing a visitor sees changes.

After the fixes: four criteria (now 1, 3, 5, 6) and these files: `lib/share_link_filter.rb`, `lib/structured_log.rb`, `config/initializers/sentry.rb`, `docs/operations.md`, `docs/app_map.yml`, and five specs (`structured_log_spec.rb` in `spec/requests` and `spec/lib`, `request_reporting_spec.rb`, `sentry_spec.rb` unchanged, `share_link_filter_spec.rb`).

Round 2, 2026-12-27: **approve**. All five fixes are in. Criterion numbers in the round 1 text above are the old ones. Build only after S2F-175 is merged, from the patterns as merged.

## Out of scope
- Running that Heroku check or changing anything on Heroku; any stage change of `catch_share_link`.
- Lines already written.
- Puma's own error lines (a malformed request, an error that escapes the app) can still carry a token.
- `LOG_FORMAT=plain`: its lines can still carry tokens, client addresses and signed file ids. It is a rollback lever; only the warning sentence is added.
- What Ruby or Rails write straight to stderr outside the logger (a crashed thread, Rails' "Error during failsafe response").

## Notes for the developer
- Files, and no others: `lib/share_link_filter.rb` (new), `lib/structured_log.rb`, `config/initializers/sentry.rb`, `docs/operations.md`, `docs/app_map.yml` (the new file and spec under `catch_share`, and its notes), and the spec files named above (`spec/initializers/sentry_spec.rb` stays unchanged).
- Compare with the token's two halves as well as the whole, as `expect_no_token` does, and never print a real one.
- No browser test: nothing a visitor sees changes.
- Invariants: spot privacy (a token opens a catch page); a log line never raises into the code that wrote it; no parameters in request lines.

## Dev
### Round 2, 2026-12-27: the review's optional points
Head 145f5a73db0d2984a0a75062327d7009ed50aafd, pushed. Still no PR, so `CI gate` has not run. Everything below "Round 1" was written at 5fca1adc.

1. Request headers: `scrub_event` now sends them through the shared filter, next to where the Referer is deleted. Headers that are nil, or not a hash, are left alone.
2. Docs: `docs/operations.md` and the `catch_share` notes in `docs/app_map.yml` now name what is filtered and what is not (hash keys, symbols, other objects in Sentry's tags and extra, Puma's own error lines, `LOG_FORMAT=plain` with signed file ids, Heroku's router line).
3. Hash keys and symbols are still not filtered; the docs say so. The 10,000-character cut is unchanged.

Red first (commit 79b5f44f, spec only): `bin/rspec spec/sentry/request_reporting_spec.rb -e 'request header'`, "sends no shared catch token in a request header": 4 failures, `expected {...} to include {"X-Request-Id" => "[Filtered]", "X-Page" => "/c/[Filtered]"}`, for the error and for the trace, plus the token's halves in what was sent. "still sends an event whose request has no headers" passed before too: it is a guard.

Checks:
- `bin/verify --fast`: green, 3666 examples, 0 failures, 64 pending, seed 25646; Vitest 73 of 73. The two I-179 failures did not appear with this seed.
- `bin/lint`, `bin/app-map --check` and `bin/tests-accompany-code` (base 7d32420a) pass. Lint first failed because this worktree had no `node_modules`; it passes after `yarn install --frozen-lockfile`.
- The changed specs with all of `spec/sentry` and `sentry_spec.rb`: 166 examples, 0 failures, also under the four SPEC_CLOCK values.
- Not run: `bin/changed-lines-coverage`, `CI gate`.

Files: `config/initializers/sentry.rb`, `docs/operations.md`, `docs/app_map.yml`, `spec/sentry/request_reporting_spec.rb`.

### Round 1
Branch pushed, head 5fca1adc8d009e35a4b170fb0f0ffbde4db851bd, on top of PR 480's head (7d32420a). No PR yet, as told: the orchestrator opens it once PR 480 is merged. CI starts only on a PR, so `CI gate` has not run.

Quick checks, 2026-12-27:
- `bin/verify --fast`: **red**, 3664 examples, 2 failures, 64 pending (seed 10573, the same two on two reruns of that order): `spec/sentry/error_context_spec.rb:84` and `spec/requests/skipper_answer_failures_spec.rb:101`. Both pass when their two files run alone. Neither comes from this card, see "Flake" below. App map and rubocop pass. It stopped before Vitest; no JavaScript changed.
- `bin/lint`, `bin/test-hygiene`, `bin/tests-accompany-code` (base 7d32420a) pass. Changed Ruby lines 27 of 27, branch arms 8 of 8 (`bin/changed-lines-coverage`, base 7d32420a).
- The changed specs with all of `spec/sentry` and `spec/initializers/sentry_spec.rb`: 164 examples, 0 failures, also under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.
- `spec/initializers/sentry_spec.rb` is untouched; `request_reporting_spec.rb` only gained one example. No file of `config/mutation.yml` is touched.
- Not run: `bin/verify` in full, `CI gate`, `bin/e2e` (nothing in a browser changes), and a by-hand production-mode boot like the one in the Why table.

Flake (on main's side, not fixed here): `spec/redis/readiness_spec.rb` stubs `Rails.cache` with a store on a closed port. If that is the first request of the run, Rack::Attack builds its cache from the stub and keeps it, so a later example that counts Sentry events sees one more, a `Redis::CannotConnectError`. On 7d32420a without this branch: seed 4 of six files fails `error_context_spec.rb:84`, and `readiness_spec.rb` alone leaves a RedisCacheStore in `Rack::Attack.cache.store`. It can turn CI red on any branch, depending on the seed. It needs an idea of its own.

Red first (commit 2d2a701d, specs only):
- `bin/rspec spec/requests/structured_log_spec.rb`, "keeps a shared catch token out, at right and altered addresses": 4 failures, the first `expected ["/c/[FILTERED]", "/c/[FILTERED]", "/c/[FILTERED]/photo"] to all eq "/c/[FILTERED]"`; the token halves were in the log
- `bin/rspec spec/lib/structured_log_spec.rb`:
  - "keeps a shared catch token out of every field": `expected: "#<KeyError: no http://www.example.com/c/[FILTERED]"`, got the token
  - "keeps it out of a request id the client chose": `to include {"request_id" => "[FILTERED]"}`, got the token
  - "keeps it out of the arguments and the error of a job outside ApplicationJob": `expected ["Enqueued GemJob ...`, with the token in the arguments and the error
  - "still writes the line when a value contains itself": got `unloggable entry: JSON::NestingError`
  - "leaves a line without a token alone": passed before, as a guard should
- `bin/rspec spec/sentry/request_reporting_spec.rb`, "sends no shared catch token in a message, tag or extra": 3 failures, the token in message, tag and extra
- `bin/rspec spec/lib/share_link_filter_spec.rb`: `NameError: uninitialized constant ShareLinkFilter`. With a stand-in that returned its input, 6 of 7 failed on the token; the seventh is the "leaves text with neither alone" guard. After the red commit I corrected two examples in this file: one expected a trailing quote and comma to go with a bare token (the pattern stops at the 64 hex digits), and the block example was simplified with the code.

Cost (test environment, this machine): 1.8 µs for a short text, 31 µs for a 10,000-character backtrace, 0.71 ms for the worst 10,000 characters tried (dashes, `%2D`, `/a--` repeated). A whole request line with its 15 fields: about 19 µs, on top of 1.6 µs for `JSON.generate`.

Files: `lib/share_link_filter.rb` (new), `lib/structured_log.rb`, `config/initializers/sentry.rb`, `docs/operations.md`, `docs/app_map.yml`, `spec/lib/share_link_filter_spec.rb` (new), `spec/lib/structured_log_spec.rb`, `spec/requests/structured_log_spec.rb`, `spec/sentry/request_reporting_spec.rb`.

For the reviewer, what I interpreted:
1. `deep` takes an optional block for values that are not a string, hash or array. The log uses it for the `to_s` step, so there is one walk. Without a block it returns them as they are, as the card says.
2. `deep` stops at 100 levels, JSON's own limit, and returns the mark. Without that, a hash that contains itself would overflow the stack, which `rescue StandardError` does not catch, and raise into the code that logged. Such a line now keeps its other fields; before, the whole line was "unloggable entry".
3. The log filters field by field, so one bad field does not cost the line.

Still open, by the card's design:
- Hash keys and symbols are not filtered, in the log or in Sentry.
- An object in Sentry's tags or extra (a `URI`, say) is not a string, so it is sent as its text, unfiltered. Nothing in the app does this today that I know of. The log does handle it.
- Sentry's request headers: closed in round 2.
- Rails drops `%` from a client's `X-Request-Id`, so a token sent there with `%2D%2D` is logged with `2D2D`, which the pattern does not know. The same goes for Sentry's tag and header.

## Review
Verdict: approve (round 1, head 5fca1adc8d009e35a4b170fb0f0ffbde4db851bd, reviewed range 7d32420a..5fca1adc). This covers the code only: there is no pull request yet, so no `CI gate`. Before release it needs a green `CI gate` on the PR's head, and the diff-identity check once S2F-175 is merged and this branch has caught up.

No blocking findings.

- Production-mode boot (real Puma, JSON log, tracing on, a local stand-in for Sentry, one shared catch without a photo): 283 JSON lines, all parse. No token for the page, its photo address, `%2D`, `.html`, `//c//`, `/more`, `/<token>`, `/%63/`, `/c%252F`, `/s/`, `/c%5C`, invalid bytes, a query, a bad query, POST, `/cable/c/`, a client `X-Request-Id`, a Referer, or 19 throttled requests. What did carry it are limits the card names: double-encoded dashes, `X-Request-Id` with `%2D%2D` (Rails leaves `2D2D`), and Puma's own two error lines.
- Unchanged lines: I compared old and new output for 45 kinds of value (numbers, times, sets, structs, URIs, other encodings, 99 to 101 levels of nesting, 200,000 characters). Identical, except: invalid UTF-8 inside a hash is now cleaned (before, the whole line was lost); UTF-16 inside a hash becomes the mark, as criterion 4 says; an object with its own `to_json`, or whose `to_s` returns no string, is written differently. I know of nothing in the app that logs one of those two.
- Nothing raises out of the formatter. A bare `BasicObject` as the message raises in the logger before the formatter is reached; not this card's code.
- Cost, slower than the developer's figures on a shared machine but the same order: 3 µs short, 47 µs for a 10,000-character backtrace, 0.71 ms worst case.
- Sentry: the patterns are S2F-175's, unchanged, and `sentry_spec.rb` is untouched and passes. One difference: text the filter can't process now becomes the mark instead of raising, which is safer.
- Tests: 250 examples in the changed specs, all of `spec/sentry` and the shared-catch request specs, 0 failures. With the old Sentry and log code, 6 fail, the ones for criteria 1 to 3. Specs were committed first; the later edits to `share_link_filter_spec.rb` are the ones Dev explains. No test removed or loosened; no file outside the card's list.
- The red `bin/verify --fast` is not this card's (I-179). `readiness_spec.rb` run first, then `error_context_spec.rb` or `skipper_answer_failures_spec.rb`, fails the same way on 7d32420a and on this head. In the second file it was line 90 here, line 101 in the developer's run. I did not rerun `bin/verify --fast`.

Optional:
- `docs/operations.md:130` says the token is filtered from Sentry "wherever it stands", but request headers are not covered: the boot sent a token given as `X-Request-Id` to Sentry in that header. Only a client that puts it there itself causes this. Filter the headers, or name the exception.
- `docs/operations.md`, "Logs": Puma's own error lines can carry a token too. The card says so, the runbook doesn't. One sentence in "The router log has every share link" would do.
- Hash keys and symbols are not filtered (Dev says so). I found nothing that puts an address there.

Review-only principles: 1 ok, 2 n/a, 3 ok (one `rubocop:disable Rails/ApplicationJob` in a spec, reason true), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 n/a, 12 ok

### Round 2, 2026-12-27 (delta since 5fca1adc)
Verdict: approve (head 76fb1d37cf210c5e4db6a2e2b99ea4b5b30de09f, PR 481; new since round 1: 79b5f44f, a0e08e40, 145f5a73 and the merge of main db2311fa). `CI gate` was still running when I looked: release needs it green on this head.

No blocking findings.

- Header filter (`config/initializers/sentry.rb:54-58`): nil headers, a string, an array, an empty hash and an event without a request all pass through unchanged. In a hash, nil, numbers and symbols stay as they are; a token in a nested array, in invalid UTF-8 or in UTF-16 becomes the mark. Ordinary headers come out identical. The Referer is still deleted, and no other line of the hook changed.
- Only a frozen headers hash raises, in the Referer `delete` that was there before; the SDK builds an unfrozen one.
- Tests: with 5fca1adc's `sentry.rb`, "sends no shared catch token in a request header" fails and the no-headers guard passes, as Dev says. The spec was committed first. The five specs of this card: 112 examples, 0 failures (seed 57576). `bin/app-map --check` and rubocop on the two changed Ruby files pass.
- Docs: the lists in `docs/operations.md` and the `catch_share` notes match the code, and round 1's optional points are closed.
- Merge: Diff identity: same (old base 7d32420a7e6fca3afad75fd394df5abba561de25, old head 145f5a73db0d2984a0a75062327d7009ed50aafd, new main db2311fa98ad904b4735f9052adc018db6507389, new head 76fb1d37cf210c5e4db6a2e2b99ea4b5b30de09f). `bin/catch-up-check` says clean; only two line numbers in `docs/app_map.yml` moved.

Optional: none.

Review-only principles (delta): 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 n/a, 12 ok

## QA
Head 76fb1d37cf210c5e4db6a2e2b99ea4b5b30de09f, PR 481, 2026-12-27. No tests added, nothing committed. No screen, so no screenshots.

| # | Result | Evidence |
|---|---|---|
| 1 | pass | `spec/requests/structured_log_spec.rb` "keeps a shared catch token out, at right and altered addresses", and the production boot below |
| 2 | pass | `spec/lib/structured_log_spec.rb` "keeps a shared catch token out of every field", "leaves a line without a token alone". Own probe in production mode: 15 token-carrying values (messages, exception, backtrace, nested values, Struct, URI, Set, UTF-16, around the 10,000 cut): no token, all valid JSON, error class and backtrace readable; 3 clean lines unchanged |
| 3 | pass | `spec/sentry/request_reporting_spec.rb` "sends no shared catch token in a message, tag or extra"; `spec/initializers/sentry_spec.rb` unchanged and green. Local stand-in for Sentry: message, tag, nested extra and exception value arrive as `[Filtered]` |
| 4 | pass | `spec/lib/share_link_filter_spec.rb` "never raises and never returns text it could not check" |

Production boot (real Puma, JSON log, tracing on, scratch database, a fake blob store so the photo really is served), the same requests against this head and against main's log and Sentry code:
- 20 addresses, each with and without the token as `X-Request-Id`: page, `%2D`, photo, `.html`, `//c//`, a query, `/more`, `/<token>`, `/%63/`, `/c%252F`, `/c%2F`, `/s/`, a changed signature, a private catch. Plus POST, HEAD, a Referer and 400 bad links from one address.
- Answers are the same in both: 200 for a good link, 200 and a JPEG for its photo, 404 for the altered, changed and private ones, 429 once throttled.
- JSON lines with a token half: 572 of 622 on main's code, 0 of 616 here, also searching for any 16-character piece. Every JSON line parses. The 404 lines still name `ActionController::RoutingError`.
- Sentry envelopes with a token: 421 of 446 on main's code, 0 of 445 here.
- Flag unset: every link is a 404 and the log is just as clean (0 of 612).

Checks:
- The five named spec files: 112 examples, 0 failures, with the normal clock and under utc-midnight, month-end, year-end and leap-day.
- With main's log and Sentry code, 7 examples fail, covering criteria 1 to 3. Four hand-made faults in the filter (rescue, scrub, digit count, `%2D`) each fail `share_link_filter_spec.rb`. No file of `config/mutation.yml` is touched.
- `bin/verify --fast`: green, 3284 examples, 0 failures, 64 pending, seed 10227. `bin/spec-for` over the changed files: green.
- On this head `CI gate`, `RSpec`, `Tests accompany code` and `Runtime smoke` are green.
- Not tested again: the limits the card names (double-encoded dashes, `%2D%2D` in `X-Request-Id`, Puma's own error lines, `LOG_FORMAT=plain`, the router log).

Verdict: pass

## Risk
Verdict: auto_merge (head 76fb1d37cf210c5e4db6a2e2b99ea4b5b30de09f, PR 481, base main db2311fa98ad904b4735f9052adc018db6507389, 2026-12-27)

- Tier: medium, 27 structural points: config 15 (`config/initializers/sentry.rb`), size 12 (383 lines, 9 files). `bin/risk-score` exit 0.
- Changed-line coverage: 100% (27/27), medium needs 90%. `bin/changed-lines-coverage --only ruby`: lines 27/27, branch arms 8/8. No JavaScript changed. SimpleCov lists only `app/` and `lib/` here, so the `sentry.rb` lines rest on `spec/sentry/request_reporting_spec.rb`, not on this number.
- Gaps: none.
- Hard stops: none. No path or added line is in secrets, billing, user data deletion, App Store or gate integrity; no test disabled or deleted. The change to Sentry and logging only filters more; `docs/feature_flags.yml` is untouched and `catch_share_link` moves no stage. The router-log questions in `docs/operations.md` stay with Scott before members get that flag.
- Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (Chrome cannot start here): 7274 examples, 0 failures, 64 pending, seed 11450. System specs rest on `CI gate`. CI's coverage artifacts could not be downloaded (the proxy refuses their host), so coverage is from this run.
- `CI gate`: success on this head; no failed check run.

## Release
Before the merge (2026-12-27T16:59Z): live is Heroku v323, commit db2311fa98ad904b4735f9052adc018db6507389 (rollback target).
Merged 2026-12-27T16:59:39Z: PR 481, squash merge 6967d9cebb55add29076b13faf94251fd1969888, by the releaser. Release not yet confirmed; the release-watcher takes it from here.

## Privacy
Verdict: pass, no blocking findings (privacy-auditor, 7d32420a..5fca1adc, 2026-12-27). 5 low findings: request headers and the docs wording were fixed in round 2 (145f5a73). Accepted: a bare token that straddles a 10,000-character cut can keep most of its digits; hash keys, symbols, Sentry `user` and `contexts` are not filtered (no app code writes a share address there). The auditor did not re-read round 2; the reviewer did.

## Log
- 2026-12-27 refiner: created
- 2026-12-27 judge: revise (gate 1, round 1). Leave out the Puma patch and the plain log format, say that the router log still has every visit's token, use `to_s` for values that are not strings. Shared filter in `lib/` and filtering every JSON line are approved as written. See Judge rulings
- 2026-12-27 refiner: made the judge's five fixes: Puma and `LOG_FORMAT=plain` out and stated as limits, new title, four criteria, router answers go to Scott, `to_s` for values that are not strings
- 2026-12-27 judge: approve (gate 1, round 2). All five fixes hold; build after S2F-175 is merged
- 2026-12-27 developer: built on PR 480's head, branch pushed (5fca1adc), no PR yet. `bin/verify --fast` red on two specs with an order dependence that is also on 7d32420a (`spec/redis/readiness_spec.rb` leaves a dead cache in Rack::Attack); everything else green, `CI gate` not run
- 2026-12-27 reviewer: approve (round 1, 5fca1adc), code only: no findings; still needs a green `CI gate` on the PR head and the diff-identity check after S2F-175 merges
- 2026-12-27 developer: round 2, the review's optional points (145f5a73): Sentry request headers filtered, docs name what is not. `bin/verify --fast` green (seed 25646), no PR yet, `CI gate` not run
- 2026-12-27 reviewer: approve (round 2, 76fb1d37, PR 481): delta only, no findings; diff identity same after the merge of main db2311fa; `CI gate` still running, must be green on this head
- 2026-12-27 qa: pass (76fb1d37, PR 481): all four criteria; production boot leaked the token on 572 JSON lines with main's code and on none here, answers unchanged; `CI gate` green; no tests added
- 2026-12-27 risk-scorer: auto_merge (76fb1d37, PR 481): medium tier, 27 points, changed lines 27/27, no gaps, no hard stops, `CI gate` green
- 2026-12-27 releaser: merged PR 481 (76fb1d37) as 6967d9cebb55add29076b13faf94251fd1969888 at 2026-12-27T16:59:39Z; rollback target v323 db2311fa; watch not started
- 2026-12-27 orchestrator: released, v324 at 17:03:24Z, healthy at 17:37Z.
