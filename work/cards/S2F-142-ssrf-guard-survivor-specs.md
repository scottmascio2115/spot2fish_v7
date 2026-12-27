---
id: S2F-142
title: The SSRF guard behind pasted links has specs that catch each of its surviving mutants, and a coverage floor of its own
status: released 
idea: I-103             # the work/ideas.md entry this came from
branch: card/S2F-142-ssrf-guard-survivor-specs
depends_on: [S2F-127]          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # invisible health work: specs and a raise-only coverage floor entry, no app/ change
hard_stop: []           # config/mutation.yml is NOT touched (that is a Scott-only gate_integrity card); floor.rb entries that only add a file are not a stop (judge 2026-12-22 ruling)
overlaps: [S2F-127, S2F-144, S2F-145]     # spec/coverage/floor.rb CRITICAL_FILES (S2F-127 adds two entries under "Spot location privacy"); S2F-144 and S2F-145 add scrubber and upload floor entries
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test]          # .claude/skills to load, e.g. [feed, spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 401
---

## Why
When a member pastes a link into a post, the server fetches that page from inside our network
(`UnfurlLinkJob` -> `PublicPageFetcher`). The fetcher is the only thing between a hostile link and
cloud metadata (169.254.169.254), Redis or Postgres. Its spec has 100% line and branch coverage, yet
a scratch mutation run (I-103) killed 59 mutants and let 22 survive: nothing pins the hop limit,
a 3xx with no Location, a Location on a non-3xx answer, an empty host, the "don't read a non-2xx
body" rule, the timeouts, or how IPv4-compatible IPv6 addresses (`::a.b.c.d`) are treated. A
regression in any of those would pass CI today.

The file is also missing from `spec/coverage/floor.rb`: the "SSRF guard" heading there lists only
`app/jobs/unfurl_link_job.rb`, the caller, not the guard it moved into.

Evidence: work/ideas.md I-103 (judge 2026-12-22, score 4.1), `app/services/public_page_fetcher.rb`
on origin/main 5382eb65, `spec/services/public_page_fetcher_spec.rb`, `spec/coverage/floor.rb:84-85`.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

All examples go in `spec/services/public_page_fetcher_spec.rb` (unit; DNS faked with the spec's
existing `dns` helper / `Resolv` stub, remote sites with WebMock, no real network). Nothing here
is seen in a browser and no controller action changes, so there is no Playwright or request level.

1. **Known gap, pinned as it is today (fix is I-118, needs Scott):** a host whose DNS answer is the
   IPv4-compatible `::127.0.0.1` or `::169.254.169.254` (`::a9fe:a9fe`) is treated as public
   (`PublicPageFetcher.public_host?` is true and `#public_address` returns it unchanged), while the
   IPv4-mapped `::ffff:10.0.0.1` is refused both as a DNS answer and as a URL literal
   (`http://[::ffff:10.0.0.1]/`) with no request made.
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` describe "known gap (I-118): IPv4-compatible ::/96 addresses are not blocked" and example "refuses IPv4-mapped private (::ffff:10.0.0.1) as a DNS answer and as a URL literal"
2. A redirect-class answer with no `Location` header ends the fetch with `nil` after exactly one
   request, and a non-redirect answer that carries a `Location` (a 404 and a 500, each pointing at
   another public page) returns `nil` and the `Location` target is never requested.
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` "returns nil for a 302 with no Location, after one request" · "does not follow a Location header on a 404 or a 500"
3. Limits are pinned by literal value: exactly 3 redirects followed by a 200 returns that page
   (the existing "gives up after three redirects" 4-hop example stays); every connection is made
   with `open_timeout` 5, `read_timeout` 5, `write_timeout` 5 and `max_retries` 0; the whole fetch
   runs under `Timeout.timeout(15)`.
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` "follows exactly three redirects to a page" · "opens each connection with 5 s timeouts and no retries" · "bounds the whole fetch at 15 seconds"
4. A URL whose host is empty (`http:///path` and `https://:443/x`) returns `nil` without any DNS
   lookup and without any request, even when DNS would answer a public address for any name.
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` "refuses a URL with an empty host without looking anything up"
5. The body of a non-2xx answer is never read: for a 404 answer, `read_body` is not called and the
   fetch returns `nil`.
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` "never reads the body of an error answer"
6. `spec/coverage/floor.rb` lists `app/services/public_page_fetcher.rb` in `CRITICAL_FILES` under a
   corrected SSRF heading that names the guard and its caller, and the floor's own wiring spec and
   the merged CI coverage both pass with it.
   Verify: unit: `spec/coverage/coverage_floor_spec.rb` "names only critical files that exist" · "gives every critical file a line minimum, and only known criteria" · CI: the aggregate RSpec job's `bin/coverage-collate` step is green

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- **No production change.** `app/services/public_page_fetcher.rb` and `app/jobs/unfurl_link_job.rb`
  are not edited. If a new example reveals a real bug other than the ::/96 gap, stop and record it
  in `## Dev` for an idea; do not fix it here.
- **The ::/96 example passes today and is labelled.** Put it in its own `describe` whose name starts
  `known gap (I-118):` with a one-line comment: "Pinned as it is; blocking ::/96 is I-118 (needs
  Scott). That card flips these expectations." Use a plain passing example: no `pending`, no
  `skip`, no `xit`. It asserts `public_host?` true / `public_address` equal to the input for
  `::127.0.0.1` and `::169.254.169.254` via the `dns` helper. It does not fetch those addresses.
  (This is what kills the `parse_address` "drop `.ipv4_mapped?`" mutant: that mutant unwraps the
  compatible form too and would block them.)
- **Literals, not constants, in the limit examples.** Write `3`, `5`, `15`, `0` in the expectations
  (or `eq(3)` against the constant) so a changed constant fails a spec. Do not stub the constants.
- Timeouts are read off the real `Net::HTTP` object, captured with `allow(Net::HTTP).to
  receive(:new).and_wrap_original` as the existing "pins the connection" example does. The 15 s
  total is checked with `expect(Timeout).to receive(:timeout).with(15).and_call_original`. No slow
  socket and no `sleep`.
- The non-2xx-body example uses the existing `instance_double(Net::HTTP, ...)` pattern from "stops
  pulling data from the site once it has a megabyte", with a `Net::HTTPNotFound` response whose
  `read_body` is spied (`expect(response).not_to have_received(:read_body)`).
- The empty-host example stubs `Resolv.getaddresses` to return the public IP for any name and then
  asserts `expect(Resolv).not_to have_received(:getaddresses)` and no WebMock request.
- **Floor entry:** add `'app/services/public_page_fetcher.rb' => { line: 100, branch: 100 }` as the
  first line under the heading, keeping `unfurl_link_job.rb` as it is. If the merged CI result for
  the file is below 100 for either criterion, use that result rounded down and say so in `## Dev`.
  No other floor number (including `OVERALL`) changes.
- **Heading text:** replace `# Fetching a member-supplied URL from inside the network (SSRF guard)`
  with `# Fetching a member-supplied URL from inside the network: the SSRF guard (PublicPageFetcher)
  and the job that calls it`.
- **Mutation evidence without touching `config/mutation.yml`:** the developer may run
  `bin/mutation-test --config <scratch file outside the repo, e.g. /tmp/ssrf_mutation.yml> --subject
  app/services/public_page_fetcher.rb` with a scratch subject listing
  `spec/services/public_page_fetcher_spec.rb`, and records killed/survived counts and any remaining
  survivor ids in `## Dev`. Target: no survivors among the ones named in I-103 (`parse_address`,
  `redirect_target` x4, `MAX_REDIRECTS`, `http_uri` hostname check, `read_capped` success check,
  OPEN/READ/TOTAL_TIMEOUT). Survivors left over are listed, not exempted.

- Judge: merge order for the spec/coverage/floor.rb editors (S2F-127, S2F-142, S2F-144, S2F-145): S2F-127 (PR 377) merges first; each of the others depends_on [S2F-127] and then merges one at a time in the order it reaches ready_to_release, catching up floor.rb on main before its merge (releaser, bin/catch-up-check). Entries are added lines only; a catch-up that changes any other floor number, or OVERALL, is a stop.
- Judge: config/mutation.yml is gate-only for Scott (hard_stop [gate_integrity], 2026-12-22 ruling); this diff must show no change to it, and the scratch config lives outside the repo or under git-ignored tmp/.
- Judge: the ::/96 example pins today's behaviour as a labelled known gap; it is not an approval of that behaviour. Blocking ::/96 stays I-118 (needs-scott).

## Out of scope
- `config/mutation.yml` (adding this file as a subject and any `equivalent:` entries): hard_stop
  [gate_integrity], Scott only; the orchestrator files it as its own small card. The diff of this
  card must show no change to it.
- Blocking `::/96` in `BLOCKED_RANGES`: I-118, needs-scott (production SSRF guard change). That
  card flips criterion 1.
- Any change to `app/`, `lib/`, `OVERALL` coverage numbers, `.github/`, `bin/`, `.claude/`.
- Whether Heroku would actually route `::7f00:1` (unverified; the sandbox has no IPv6 sockets).

## Notes for the developer
- Files: `spec/services/public_page_fetcher_spec.rb`, `spec/coverage/floor.rb`. Both already map to
  features (`posts` and `platform` in `docs/app_map.yml`); no app map change expected; run
  `bin/app-map --check` anyway.
- `bin/spec-for app/services/public_page_fetcher.rb` runs the right specs; `--fast` is enough for the
  inner loop.
- Keep the spec's `around` block that enables WebMock with `disable_net_connect!`; no example may
  touch the network. The redirect-to-blocked table at "redirects to somewhere that is not public"
  is a good place for the IPv4-mapped URL literal if it fits there.
- Ruby 3.4's `IPAddr#native` unwraps both mapped and compatible forms, and `URI.parse('http:///x')`
  gives a `URI::HTTP` with `hostname == ""`: confirm on 3.4.13 when writing criteria 1 and 4.
- Mutant ids: `redirect_target`'s four `&&` mutants are only reachable through a 3xx without
  Location (lhs-only mutant: `URI.join(uri, nil)` raises) and a non-3xx, non-2xx with Location (rhs
  only). A 200 with Location never reaches `redirect_target`, so it does not kill them.
- Invariants: none of spot privacy, feed seed, Skipper caps, N+1 or `ensure_eula!` apply (service
  spec only). Untrusted-input rule: the example URLs are test fixtures using reserved names
  (`*.example.test`, `*.invalid`), never real hosts.

## Log
- 2026-12-22 refiner: created from I-103 (judge 2026-12-22 picked, health 1 of 4); code read on origin/main 5382eb65; id S2F-142 checked free in work/cards, origin/main and all branches.
- 2026-12-22 judge: approve (gate 1): 6 observable criteria, Verify in spec/services/public_page_fetcher_spec.rb and spec/coverage/coverage_floor_spec.rb, no app/ change, depends_on [S2F-127] for floor.rb order

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/401 (branch card/S2F-142-ssrf-guard-survivor-specs, cut from origin/main 5382eb65, head 62f6c544)
- Quick checks (2026-12-22): `bin/verify --fast` exit 0 (2436 examples, 0 failures); `bin/lint` passed; `bin/app-map --check` OK; `bin/tests-accompany-code --base origin/main` passed (no behaviour change in app/ or lib/); rubocop clean on both files. The fetcher and floor specs pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (76 examples, 0 failures each; after round 1 the fetcher spec alone runs 69 examples, 0 failures). No dated records are created.
- CI gate on head 62f6c544: **green** (2026-12-22). Every check succeeded, including the aggregate `RSpec` job (its `bin/coverage-collate` applies the new floor entry), RSpec system and non-system, Playwright e2e, RuboCop and Tests accompany code.
- CI gate on head b744d236 (round 1 fix): **green** (2026-12-22), completed/success.
- Red first: there is no app code in this card. Each new example pins current behaviour, so its "red" is the mutant it kills. Scratch config `/tmp/ssrf_mutation.yml` (outside the repo) has one subject: `app/services/public_page_fetcher.rb` with `spec/services/public_page_fetcher_spec.rb`. Command: `bin/mutation-test --config /tmp/ssrf_mutation.yml --subject app/services/public_page_fetcher.rb`.
  - Before (origin/main): 81 mutants, 59 killed, **22 survived**. After: 81 mutants, **78 killed, 3 survived**.
  - Survivors killed, with the example that kills each:
    - MAX_REDIRECTS 3->2 and `#follow` 1->0: "follows exactly three redirects to a page"
    - OPEN_TIMEOUT 5->4/6, READ_TIMEOUT 5->4/6 and `#connection` max_retries 0->1: "opens each connection with 5 s timeouts and no retries"
    - TOTAL_TIMEOUT 15->14/16: "bounds the whole fetch at 15 seconds"
    - The four `redirect_target` mutants (drop `.is_a?`, keep left, keep right, &&->||): "returns nil for a 302 with no Location, after one request" (keep-left: `URI.join(uri, nil)` raises ArgumentError, which is not rescued) and "does not follow a Location header on a 404 or a 500"
    - `http_uri` drop `.hostname` and keep-left: "refuses a URL with an empty host without looking anything up"
    - `parse_address` drop `.ipv4_mapped?`: describe "known gap (I-118): IPv4-compatible ::/96 addresses are not blocked"
    - `read_capped` drop `.is_a?`: "never reads the body of an error answer"
    - MAX_BYTES 1_000_000->999999 (extra): "keeps exactly the first 1,000,000 bytes of a longer body"
    - `resolve` keep-right (`||`; extra): "never looks up an IPv6 literal". The `::ffff:10.0.0.1` literal does not kill this mutant because it ends in `.1` and so matches NUMERIC_HOST; `[::1]` and `[fd00::1]` do kill it.
  - Round 1 fix: `public_page_fetcher.rb:142 #get: drop '.request_uri'` is killed by "asks for the request path as a string, so Net::HTTP sets the Host header". That example uses the instance_double(Net::HTTP) pattern and expects `request_get` with `'/redfish'` and `hash_including('User-Agent' => USER_AGENT)`. Re-run of the scratch config on head b744d236: 81 mutants, **79 killed, 2 survived**.
  - **Survivors left, listed and not exempted.** None of them is among the survivors I-103 named.
    - `app/services/public_page_fetcher.rb:79 #public_address: change number: 0 -> -1`
    - `app/services/public_page_fetcher.rb:79 #public_address: change number: 1 -> 2`
    - Both are equivalent, and the reviewer agreed in round 1. They only change the `min_by` sort keys, and IPv4 still sorts before IPv6, which is the only order anyone can observe. Whether to list them under `equivalent:` is for the separate config/mutation.yml card (Scott only).
- Floor: `'app/services/public_page_fetcher.rb' => { line: 100, branch: 100 }` is the first line under the corrected heading. Locally the fetcher and job specs cover the file at 75/75 lines and 20/20 branches. The heading is the card's text, wrapped onto two comment lines because on one line it would be over 120 characters (Layout/LineLength). No other floor number and no OVERALL number changed.
- bin/e2e: not applicable. This is a service spec only, with no browser-visible change and no route.
- Files changed: `spec/services/public_page_fetcher_spec.rb` (+118 in round 0, +15 in round 1), `spec/coverage/floor.rb` (+3/-1). No change to `app/`, `lib/` or `config/mutation.yml`.
- For the reviewer: the two "extra" examples (MAX_BYTES literal, IPv6 literal never looked up) go beyond the criteria. They kill survivors the scratch run found and are in the same spec file. The ::/96 describe pins today's behaviour and does not approve it (I-118 flips it). No real bug turned up besides the ::/96 gap.
- Review round 1:
  1. Done, using the preferred fix. The `.request_uri` mutant was not equivalent, as the review said. The new example in `spec/services/public_page_fetcher_spec.rb` (in describe 'a public page', after "never reads the body of an error answer") kills it. It has a two-line comment that explains the bracketed-Host reason. The survivor list above is corrected, and the mutant is no longer an `equivalent:` candidate. Commit b744d236, specs only. Fetcher spec: 69/0. rubocop is clean.
  - Optional item (the 302 example's redundant assertion): left unchanged, because it does no harm and the instruction was to keep the change minimal.

## Review
- History: Round 1 (2026-12-22): changes, 1 finding. The `#get` drop `.request_uri` mutant is not equivalent (an IPv6-literal URL gets an unbracketed, malformed Host).
- Round 2 (2026-12-22, reviewer): diff 62f6c544..b744d236 (one commit, b744d236, spec only). Full branch diff 5382eb65..b744d236, merge-base = origin/main 5382eb65. CI gate on b744d236 is `completed/success`. I could not re-run the specs locally because the scratch worktree uses the wrong Ruby version (3.3.6 instead of 3.4.13), so this verdict relies on the green CI gate.

Verdict: approve

No findings.

Round 1 finding 1 is resolved:
- `spec/services/public_page_fetcher_spec.rb:159-173`: the new example "asks for the request path as a string, so Net::HTTP sets the Host header" uses the card's `instance_double(Net::HTTP, ...)` pattern. It asserts `request_get` received `'/redfish'` (from `let(:url)` at line 13) and `hash_including('User-Agent' => described_class::USER_AGENT)`. Under the mutant, `request_get` receives a `URI::HTTPS`. Neither `'/redfish' === uri` nor `==` holds for it, so the expectation fails and the mutant is killed. The comment states the bracketed-Host reason correctly. The 404 response keeps the example clear of the body path. The stub replaces Net::HTTP, not the fetcher.
- `## Dev` now records 81 mutants, 79 killed, 2 survived. The `.request_uri` mutant is no longer offered as an `equivalent:` candidate. The two remaining survivors (`#public_address` `min_by` keys 0 -> -1 and 1 -> 2) are equivalent, as round 1 found: only the IPv4-before-IPv6 order is observable and both mutants keep it. They are listed, not exempted.
- Scope: the round-2 diff touches only the spec file. There is no change under `app/`, `lib/`, `config/` (including `config/mutation.yml`), `.github/` or `bin/`. No example was deleted, skipped or loosened. The tests-first order holds (5ff0cc6c specs, 62f6c544 floor, b744d236 spec), and there is no app code.
- Round 1's "Checked and fine" list still holds for the unchanged parts of the diff (criteria 1-6, known-gap describe, floor.rb +3/-1, no OVERALL change, reserved fixture hosts, WebMock `disable_net_connect!` kept).

Optional:
- Unchanged from round 1: the 302-no-Location example's `a_request(:any, /.*/) ... once` already implies the `first ... once` assertion.

Review-only principles: 1 ok · 2 n/a · 3 ok (none added) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (each new example kills a mutant, including the round-2 one; the instance_double stands in for Net::HTTP, not the fetcher) · 10 n/a · 11 n/a · 12 ok

## QA
- History: Round 1 (2026-12-22, QA): pass. Head b744d236, no tests added.

Checked in worktree /home/user/wt/S2F-142 on head b744d236 (Ruby 3.4.13). I checked each criterion against its named example. Then I broke the code in my head (flipped the condition, moved the limit by one) and confirmed that a named example fails.

| # | Criterion | Result | Evidence |
| - | --------- | ------ | -------- |
| 1 | ::/96 pinned as a known gap; ::ffff:10.0.0.1 refused as a DNS answer and as a URL literal | pass | describe "known gap (I-118): IPv4-compatible ::/96 addresses are not blocked" covers ::127.0.0.1 and ::169.254.169.254 (= ::a9fe:a9fe). "refuses IPv4-mapped private (::ffff:10.0.0.1) as a DNS answer and as a URL literal" asserts no request was made. Dropping `.ipv4_mapped?` fails both. Adding ::/96 to BLOCKED_RANGES fails the known-gap pair, as intended for I-118. |
| 2 | 302 without Location: nil after one request; Location on a 404/500 is not followed | pass | "returns nil for a 302 with no Location, after one request" · "does not follow a Location header on a 404 or a 500" (target asserted not requested). These kill all four `redirect_target` `&&` mutants. |
| 3 | Limits pinned by literal value: 3 redirects, 5/5/5 s timeouts, 0 retries, 15 s total | pass | "follows exactly three redirects to a page" (4 requests; MAX_REDIRECTS 2 fails it, and the 4-hop "gives up after three redirects" catches 4) · "opens each connection with 5 s timeouts and no retries" (real Net::HTTP via and_wrap_original) · "bounds the whole fetch at 15 seconds" (`Timeout.timeout(15)`, no sleep) |
| 4 | Empty host (`http:///path`, `https://:443/x`): nil, no DNS lookup, no request | pass | "refuses a URL with an empty host without looking anything up". `Resolv.getaddresses` is stubbed to answer the public IP and asserted not received; no WebMock request is made. |
| 5 | A non-2xx body is never read | pass | "never reads the body of an error answer" (`Net::HTTPNotFound`, `read_body` spied and not received) |
| 6 | Floor entry under the corrected heading; the wiring spec and CI collate pass | pass | `spec/coverage/floor.rb` has `public_page_fetcher.rb => { line: 100, branch: 100 }` first under the card's heading (wrapped to two lines). No other number changes. "names only critical files that exist" and "gives every critical file a line minimum, and only known criteria" pass. On CI the aggregate `RSpec` job (check run 157379353707) ran `bin/coverage-collate`, which applies `CoverageFloor`, and it passed (97.84% line / 90.83% branch overall). |

- Mutation: `bin/mutation-test --config /tmp/ssrf_mutation.yml --subject app/services/public_page_fetcher.rb` gives 81 mutants, **79 killed, 2 survived** (matches `## Dev`). The survivors are `:79 #public_address` change number 0 -> -1 and 1 -> 2. They are equivalent: IPv4 still sorts before IPv6. They are listed here, not exempted. `config/mutation.yml` is unchanged.
- Time: the fetcher, floor and unfurl job specs give 88 examples, 0 failures under each of SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. They create no dated records.
- Scope: the diff against origin/main touches only `spec/services/public_page_fetcher_spec.rb` and `spec/coverage/floor.rb`. Nothing changes under app/, lib/ or config/. There is no flag and no UI, so no browser, mobile or `:app` pass is needed. `ios: false`.
- SSRF probes of the real `UnfurlLinkJob` -> `PublicPageFetcher` on the branch. Real DNS and real sockets were used, against a local stub HTTP server on 127.0.0.1:8099. The sandbox has no development DB and no `ip` command, so I ran it with `RAILS_ENV=test bin/rails runner` against this worktree's test DB, with the rows rolled back. Net::HTTP#start was wrapped to log each connection attempt (observation only).
  - Refused with no connection attempt and no stub hit (`public_host?` false, link_title nil):
    - decimal `http://2130706433/`, octal `http://0177.0.0.1/`, hex `0x7f000001`, short form `127.1` and trailing-dot `127.0.0.1.`
    - `0.0.0.0` and `0`
    - `localhost`, `localhost.` and `LOCALHOST.`
    - `[::1]`, `[::ffff:127.0.0.1]`, `[::ffff:7f00:1]` and `[0:0:0:0:0:ffff:7f00:1]`
  - Redirect probe: a WebMock-faked public first hop answered 302, and WebMock blocked every real connection (no real metadata host was contacted). These Location targets all gave nil, with only the first hop requested:
    - `http://169.254.169.254/latest/meta-data/`, `169.254.169.254.`, `2852039166`, `0251.0376.0251.0376` and `0xa9fea9fe`
    - `[::ffff:169.254.169.254]`, `[::ffff:a9fe:a9fe]` and the scheme-relative `//169.254.169.254/`
    - a name resolving to 169.254.169.254, and a name resolving to public + 169.254.169.254
    - `localhost.`, `file:///etc/passwd` and `gopher://127.0.0.1:6379/`
  - Known gap I-118, reproduced: `[::127.0.0.1]` and `[::7f00:1]` pass the guard, and a connection to `::127.0.0.1` is attempted. It fails here only because the sandbox has no IPv6. A 302 to `[::a9fe:a9fe]`, or to a name whose DNS answer is `::a9fe:a9fe`, is followed: the GET is sent, and WebMock is what stops it.
  - **New candidate beyond I-118 (not fixed; for an idea):** IPv4-translated addresses `::ffff:0:a.b.c.d` (`::ffff:0:0:0/96`, the obsolete SIIT prefix from RFC 2765) are treated as public. `public_address('::ffff:0:7f00:1')` and `public_address('::ffff:0:a9fe:a9fe')` return the input. The prefix is outside `::/96`, so I-118 as scoped would not block it. Unlike `::ffff:a.b.c.d`, the OS does not unwrap it to IPv4. It reaches IPv4 only through a SIIT translator on the egress path, so it is lower risk than I-118 and, like I-118, whether it routes is unverified here (no IPv6). Suggest that I-118 block `::ffff:0:0:0/96` alongside `::/96`. `::10.0.0.1` and `::192.168.1.1` are also public today, as part of ::/96 (I-118).
- Ran: `bin/rspec` on the two card specs (77/0) and on the 13 named Verify examples (13/0). `bin/verify --fast` (exit 0). `bin/spec-for --no-system app/services/public_page_fetcher.rb spec/coverage/floor.rb`: 2437 examples, 0 failures, 63 pending. The pending ones are Azurite and real-Redis specs, which skip locally and are green in CI. `bin/spec-for` on the branch diff alone maps no specs, because the changed files are specs. Full `bin/verify` was not run (CI gate).
- CI gate on b744d236: completed/success. Tests accompany code, RSpec (aggregate, system, non-system), Playwright and RuboCop are all success.
- No tests added and no push. The head stays b744d236.

Verdict: pass

## Risk
- History: Round 1 (2026-12-22, risk scorer): auto_merge / low on head b744d236, 0 gaps.

Verdict: auto_merge

- Head b744d236, scored against merge-base 5382eb65 (`bin/risk-score --base origin/main --head HEAD`, exit 0). origin/main is now fd4f6f30 (S2F-153, #385), one commit past the merge-base; a trial `git merge-tree` of the head with it has no conflicts.
- Tier: low. Structural points: 6. Factor: size +6 (138 lines changed, 2 files). No area factors.
- Changed-line coverage: 100% by the script (0/0: no executable line changed under `app/` or `lib/`); the tier needs 80%. Because that ratio is vacuous, the guarded files were also read from the local resultset: `app/services/public_page_fetcher.rb` 75/75 lines, 20/20 branches; `app/jobs/unfurl_link_job.rb` 40/40 lines, 24/24 branches.
- Gaps: none.
- Hard stops: none. `config/mutation.yml` is unchanged. `spec/coverage/floor.rb` adds one `CRITICAL_FILES` entry and rewords its heading comment; no existing number changes.
- Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, system specs cannot start Chrome): 5632 examples, 0 failures, 63 pending. I-120 did not appear. System specs rely on CI.
- CI on b744d236: `CI gate` completed/success; no failed check run (`RSpec (system)` success).
- Script sanity check: not raised. The diff is specs plus the floor entry, with no runtime change. The `::/96` known gap (I-118) and the `::ffff:0:0:0/96` candidate in `## QA` describe behaviour already on main, not something this diff adds.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 401), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
