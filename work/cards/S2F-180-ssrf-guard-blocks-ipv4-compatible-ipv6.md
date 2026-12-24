---
id: S2F-180
title: A pasted link that resolves to an IPv4-compatible or IPv4-translated IPv6 address (::127.0.0.1, ::ffff:0:a9fe:a9fe) is never fetched
status: released
idea: I-118
branch: card/S2F-180-ssrf-guard-blocks-ipv4-compatible-ipv6
depends_on: [S2F-142]   # S2F-142 arrives in batch PR 411 (claude/test-batch-2026-12-22) with the "known gap (I-118)" examples this card flips
touches_schema: false
ios: false
flag: none              # security fix to a server-side guard; nothing an angler sees changes for any real site
hard_stop: []           # production SSRF guard change (idea was needs-scott); Scott approved 2026-12-22T14:34Z
overlaps: [S2F-142, S2F-181]  # spec/services/public_page_fetcher_spec.rb (S2F-142 via PR 411); S2F-181 makes this file a mutation subject and depends on this card
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 417
---

## Why
When a member pastes a link, the server fetches it from inside our network (`UnfurlLinkJob` ->
`PublicPageFetcher`). `BLOCKED_RANGES` (`app/services/public_page_fetcher.rb:46-51`) blocks the
IPv4-mapped form `::ffff:127.0.0.1` (unwrapped by `parse_address`) but not the deprecated
IPv4-compatible form `::a.b.c.d` (`::/96`) or the IPv4-translated form `::ffff:0:a.b.c.d`
(`::ffff:0:0:0/96`, RFC 2765). So a link whose host resolves to `::127.0.0.1` or
`::169.254.169.254` passes the guard and a connection is attempted (S2F-142 QA reproduced it; the
sandbox has no IPv6, so whether Heroku routes it is unverified). S2F-142 pinned this as a labelled
known gap; this card closes it.

Evidence: work/ideas.md I-118 (and I-103, S2F-142 `## QA`). Scott approved 2026-12-22T14:34Z
("Close the security gap in the link-preview guard").

## Acceptance criteria
Unit examples go in `spec/services/public_page_fetcher_spec.rb` (DNS faked with the spec's `dns`
helper, sites with WebMock, `disable_net_connect!`, no real network). Nothing changes in a browser
for any real site (the preview of a blocked link was already absent in practice), so there is no
Playwright level; the request level proves the pasted-link path end to end.

1. A host whose DNS answer is any IPv4-compatible address is refused: `::127.0.0.1`,
   `::169.254.169.254`, `::10.0.0.1` and `::8.8.8.8` (the whole `::/96` range, even a public IPv4 in
   that form). `fetch` returns nil, `public_host?` is false, `public_address` is nil and no request is
   made.
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` describe "addresses it will not connect to", table entries "IPv4-compatible loopback (::127.0.0.1)", "IPv4-compatible metadata (::169.254.169.254)", "IPv4-compatible private (::10.0.0.1)", "IPv4-compatible public (::8.8.8.8)"
2. A host whose DNS answer is an IPv4-translated address is refused the same way: `::ffff:0:7f00:1`,
   `::ffff:0:a9fe:a9fe` and `::ffff:0:808:808`.
   Verify: unit: same table, entries "IPv4-translated loopback (::ffff:0:7f00:1)", "IPv4-translated metadata (::ffff:0:a9fe:a9fe)", "IPv4-translated public (::ffff:0:808:808)"
3. The same addresses as URL literals (`http://[::127.0.0.1]/`, `http://[::a9fe:a9fe]/`,
   `http://[::ffff:0:a9fe:a9fe]/`) return nil with no DNS lookup and no request.
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` "refuses IPv4-compatible and IPv4-translated URL literals without looking anything up"
4. A public page that redirects to `http://[::a9fe:a9fe]/` or to a name whose DNS answer is
   `::169.254.169.254` ends the fetch with nil after the first hop; the target is never requested.
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` describe "redirects to somewhere that is not public", entries for both targets
5. Real public addresses still pass: `2606:4700:4700::1111`, `93.184.216.34` and the IPv4-mapped
   public `::ffff:8.8.8.8` (unwrapped to `8.8.8.8`) give `public_host?` true.
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` "accepts ordinary public addresses" (extended with `::ffff:8.8.8.8`)
6. The S2F-142 describe "known gap (I-118): IPv4-compatible ::/96 addresses are not blocked" no
   longer exists; its two addresses now sit in the refusal table (criterion 1).
   Verify: unit: `spec/services/public_page_fetcher_spec.rb` (no example named "known gap (I-118)"; reviewer greps)
7. A signed-in member who posts a link whose host resolves to `::169.254.169.254` gets the post
   saved with its bare link card; running the enqueued `UnfurlLinkJob` makes no outbound request and
   leaves `link_title`, `link_description` and `link_image_url` blank.
   Verify: integration: `spec/requests/posts_spec.rb` "never fetches a pasted link whose host resolves to an IPv4-compatible IPv6 address" · unit: `spec/jobs/unfurl_link_job_spec.rb` "skips a link whose host resolves to ::127.0.0.1 or ::ffff:0:7f00:1 without fetching it"

## Design decisions
- Add exactly two entries to `BLOCKED_RANGES`: `::/96` and `::ffff:0:0:0/96`. Keep every existing
  entry, including `::/128` and `::1/128` (now inside `::/96`; kept so the list still reads as the
  named cases). Do not touch `parse_address`: blocking the whole range is stricter than unwrapping
  the compatible form, and keeps `::8.8.8.8` refused (criterion 1), which is the example that kills
  the "drop `.ipv4_mapped?`" mutant once the range is blocked.
- Update the comment above `BLOCKED_RANGES` to name the IPv4-compatible (`::/96`) and
  IPv4-translated (`::ffff:0:0:0/96`) ranges as deprecated forms that wrap an IPv4 address.
- Flip, don't delete: move `::127.0.0.1` and `::169.254.169.254` from the known-gap describe into
  the refusal table and delete the then-empty describe and its comment.
- The request spec uses a hostname (`compat.example.test`) with `Resolv.getaddresses` stubbed, not
  an IPv6 literal, so it does not depend on `EmbeddableLink` URL validation of bracketed hosts.
  Perform the job with `perform_enqueued_jobs` and assert `a_request(:any, /.*/)` not made.
- No feature flag: this is a guard on a server-side fetch, and no real site has an address in
  either deprecated range. No new outbound host, env var or route.
- Tests first: the new table entries and the request/job examples are committed before the
  `BLOCKED_RANGES` change and fail on the code as it is (the PR's commit order shows it).

## Out of scope
- Adding `public_page_fetcher.rb` to `config/mutation.yml` (S2F-181, which depends on this card).
- Any other range, DNS rebinding change, timeout or redirect-limit change.
- Verifying whether Heroku routes `::/96` (no IPv6 in the sandbox; irrelevant once blocked).

## Notes for the developer
- Files: `app/services/public_page_fetcher.rb`, `spec/services/public_page_fetcher_spec.rb`,
  `spec/requests/posts_spec.rb`, `spec/jobs/unfurl_link_job_spec.rb`. All are already mapped
  (`posts` feature in `docs/app_map.yml`); run `bin/app-map --check`.
- Cut the branch from main after batch PR 411 has merged (or stack on `claude/test-batch-2026-12-22`
  and say so in the PR body), because the examples being flipped arrive there.
- `IPAddr.new('::ffff:0:0:0/96')` is the translated prefix (`0:0:0:0:ffff:0:0:0/96`), distinct
  from the mapped `::ffff:0:0/96`; confirm on Ruby 3.4.13 that `::ffff:8.8.8.8` is still unwrapped
  and accepted (criterion 5).
- `bin/spec-for app/services/public_page_fetcher.rb` runs the right specs.
- Invariants: none of spot privacy, feed seed/anchor, Skipper caps or `ensure_eula!` change; N+1
  guard unaffected. Fixture hosts use reserved names (`*.example.test`) only.
- Hard stop note: Scott approved 2026-12-22T14:34Z (his "yes" to "Close the security gap in the
  link-preview guard").

## Log
- 2026-12-22 refiner: created from I-118 (Scott approved 2026-12-22T14:34Z); code read on origin/main ffd1bca8 and batch branch 7eb2772a. Status approved per orchestrator.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/417 (base main). It is stacked on PR 411 (branch cut from `origin/claude/test-batch-2026-12-22` at 7eb2772a) and must merge after #411. Until then the diff against main also shows #411's commits; S2F-180 is only `3f47a17c` (failing specs) and `e6d455b5` (fix). Worktree: /home/user/wt/S2F-180.
- Quick checks (2026-12-22): `bin/verify --fast` passed. `bin/lint` passed (ERB lint, ESLint, tsc, migration guard). `bin/tests-accompany-code --base origin/main` ok. Specs for the change: 111 examples, 0 failures under SPEC_CLOCK `utc-midnight`, `month-end`, `year-end` and `leap-day`.
- CI gate on e6d455b5: green (completed success, 2026-12-22).
- Red first (all run before the fix, with `bin/rspec spec/services/public_page_fetcher_spec.rb spec/jobs/unfurl_link_job_spec.rb spec/requests/posts_spec.rb` on 3f47a17c: 111 examples, 12 failures):
  - `public_page_fetcher_spec.rb` "refuses IPv4-compatible loopback (::127.0.0.1)", "... metadata (::169.254.169.254)", "... private (::10.0.0.1)", "... public (::8.8.8.8)", "refuses IPv4-translated loopback (::ffff:0:7f00:1)", "... metadata (::ffff:0:a9fe:a9fe)", "... public (::ffff:0:808:808)": `WebMock::NetConnectNotAllowedError` raised from `http.request_get` (the guard passed them, so a connection was attempted).
  - `public_page_fetcher_spec.rb` "refuses IPv4-compatible and IPv4-translated URL literals without looking anything up": `expected: nil` (it returned a page from the stubbed site).
  - `public_page_fetcher_spec.rb` "does not follow a redirect to an IPv4-compatible metadata literal (::a9fe:a9fe)" and "... a name that resolves to IPv4-compatible metadata (::169.254.169.254)": `WebMock::NetConnectNotAllowedError` on the second hop.
  - `spec/requests/posts_spec.rb:64` "never fetches a pasted link whose host resolves to an IPv4-compatible IPv6 address": `... but had attributes {... link_title: "Metadata" ...}`.
  - `spec/jobs/unfurl_link_job_spec.rb:87` "skips a link whose host resolves to ::127.0.0.1 or ::ffff:0:7f00:1 without fetching it": `... but had attributes {... link_title: "Internal admin"}`.
  - Criterion 5 ("accepts ordinary public addresses" with `::ffff:8.8.8.8`) passed both before and after. It is a regression guard, and the card expects nothing to change there.
- bin/e2e: not applicable. The card has no Playwright level, and no e2e spec or route was added.
- Files changed: `app/services/public_page_fetcher.rb` (`::/96` and `::ffff:0:0:0/96` added to `BLOCKED_RANGES`, comment updated; `parse_address` untouched), `spec/services/public_page_fetcher_spec.rb`, `spec/jobs/unfurl_link_job_spec.rb`, `spec/requests/posts_spec.rb`. All were already mapped under `posts` in `docs/app_map.yml`, so the map did not change.
- For the reviewer:
  - The existing refusal-table example now also asserts that `public_address` is nil (criterion 1). This makes all 20 existing entries stricter.
  - The request and job examples turn WebMock on locally and switch it off in `ensure`, as `public_page_fetcher_spec.rb` does, because WebMock is not global in this suite.
  - Confirmed on Ruby 3.4.13: `IPAddr.new('::ffff:0:0:0/96')` is `0:0:0:0:ffff:0:0:0/96`, which does not contain the mapped `::ffff:8.8.8.8`; that address is still unwrapped to `8.8.8.8` and accepted.

## Review
History: round 1 (2026-12-22): approve, head e6d455b5 (range 7eb2772a..e6d455b5), no findings. Round 2 (2026-12-22): diff identity same after catch-up with main 7d1dca60 (head e7a7b7f1), approve kept.

Round 3 (2026-12-22, code-reviewer): re-review after the second catch-up merge with main 6410a451.

Diff identity: same. old base 7d1dca60, old head e7a7b7f1, new main 6410a451, new head 8807a350. `bin/catch-up-check --old-base 7d1dca60 --old-head e7a7b7f1 --new-main 6410a451 --new-head 8807a350` printed `Catch-up: clean` (exit 0), and a direct comparison of `git diff 7d1dca60 e7a7b7f1` with `git diff 6410a451 8807a350` ignoring `index` lines showed no difference. The merge base of 8807a350 with 6410a451 is 6410a451. I read the card's changed files again (`app/services/public_page_fetcher.rb`, `spec/services/public_page_fetcher_spec.rb`, `spec/jobs/unfurl_link_job_spec.rb`, `spec/requests/posts_spec.rb`); they match rounds 1 and 2.

CI gate on 8807a350: completed, success.

Verdict: approve (kept from round 1)

Findings: none.

Review-only principles: 1 ok · 2 n/a · 3 n/a (none) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 n/a · 12 ok (carried from round 1, since the diff is unchanged)

## QA
History: round 1 (this one).

Tested head e6d455b5 in /home/user/wt/S2F-180 (diff vs origin/claude/test-batch-2026-12-22). No tests added and nothing committed or pushed.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | `::/96` refused (`::127.0.0.1`, `::169.254.169.254`, `::10.0.0.1`, `::8.8.8.8`) | pass | Refusal-table entries "IPv4-compatible loopback/metadata/private/public" assert `fetch` nil, `public_host?` false, `public_address` nil and no request. Runner probe with stubbed `Resolv.getaddresses`: `::127.0.0.1`, `::169.254.169.254`, `::8.8.8.8` gave `public_host?` false, `public_address` nil, fetch nil, 0 requests. Mutant without `::/96`: 7 failures. |
| 2 | `::ffff:0:0:0/96` refused | pass | Entries "IPv4-translated loopback/metadata/public". Runner: `::ffff:0:7f00:1` and `::ffff:0:a9fe:a9fe` refused, 0 requests. Mutant without `::ffff:0:0:0/96`: 4 failures. Mutant with the wrong prefix `::ffff:0:0/96`: 4 failures. |
| 3 | URL literals refused, no DNS lookup and no request | pass | "refuses IPv4-compatible and IPv4-translated URL literals without looking anything up". Runner: `http://[::127.0.0.1]/` and `http://[::ffff:0:7f00:1]/` gave nil with 0 requests. |
| 4 | Redirect to `[::a9fe:a9fe]` or to a name resolving to `::169.254.169.254` stops after hop 1 | pass | "does not follow a redirect to an IPv4-compatible metadata literal (::a9fe:a9fe)" and "... a name that resolves to IPv4-compatible metadata (::169.254.169.254)" (exactly 1 request). Runner, public first hop answering 302: Location `[::a9fe:a9fe]`, `[::127.0.0.1]`, `[::ffff:0:a9fe:a9fe]`, `[0:0:0:0:0:0:a9fe:a9fe]`, `[::169.254.169.254]`, `[::ffff:0:169.254.169.254]` and `compat.example.test` (DNS `::169.254.169.254`) each gave nil, and only the first hop was requested. Control: a redirect to `[2606:4700:4700::1111]` was followed (2 requests, Page). |
| 5 | Public addresses still pass (`2606:4700:4700::1111`, `93.184.216.34`, `::ffff:8.8.8.8`) | pass | "accepts ordinary public addresses". Runner: `::ffff:8.8.8.8` gave `public_host?` true and `public_address` "8.8.8.8" (unwrapped), and was fetched. `2606:4700:4700::1111` gave true and was fetched. |
| 6 | "known gap (I-118)" describe gone | pass | `grep -c "known gap (I-118)"` returns 0. Both of its addresses are now in the refusal table. |
| 7 | Pasted link resolving to `::169.254.169.254`: post saved bare, job makes no request | pass | `spec/requests/posts_spec.rb:64` and `spec/jobs/unfurl_link_job_spec.rb:87` both assert blank link_title/description/image_url and no request. |

Other checks:
- Red without the fix: `app/services/public_page_fetcher.rb` from the batch base gave 111 examples, 12 failures (every new example; criterion 5 passes either way, as the card says). Restored afterwards.
- SPEC_CLOCK `utc-midnight`, `month-end`, `year-end`, `leap-day`: 111 examples, 0 failures each. The specs create no dated records that depend on the clock.
- Unhappy paths: signed-out, other-user and blocked-user posting are unchanged by this diff (the guard is server-side only). Not applicable: flag (none), iOS (false), UI (nothing visible changes).
- Checks on e6d455b5 (REST): `CI gate`, `Tests accompany code`, RSpec, Vitest and "Changed JS lines are tested" all succeeded. `public_page_fetcher.rb` is not yet in `config/mutation.yml` (S2F-181); the three manual range mutants above were all killed.
- Gates run: `bin/verify --fast` passed (4677 examples, 0 failures; rubocop no offenses; Vitest 195 passed). `bin/spec-for --no-system` over the card's files: 243 examples, 0 failures; Vitest 20 passed.
- Note, out of scope and not a finding: other addresses in reserved `0000::/8` outside the two ranges (for example `::1:7f00:1`, `::ffff:1:7f00:1`) are still treated as public. They do not wrap IPv4 in any standard form and are not routable. Blocking all of `0000::/8` could be a separate idea, but the card rules out other ranges.

Verdict: pass

## Risk
Verdict: auto_merge
History: round 1, head e6d455b5 vs origin/main 7d1dca60, auto_merge/low; this is round 2.

- Head 8807a350 (PR 417), clean catch-up to origin/main 6410a451, scored against that same main.
- Tier low, 0 structural points, no factors (4 files, 104 lines). Script exit 0.
- Changed-line coverage 100% (0 of 0 executable lines), tier needs 80%. The only app change is the `BLOCKED_RANGES` literal and its comment, which SimpleCov does not count, so the percentage proves nothing here. The proof is the refusal-table, redirect, request and job examples (`## QA`).
- Gaps: none.
- Hard stops: none from the script or the card (`hard_stop: []`).
- CI: `CI gate` completed success on 8807a350; no failed check runs.
- Local specs: all non-system specs in two legs, 6068 examples, 0 failures, 63 pending. System specs cannot start Chrome in a cloud session and rest on `CI gate`. Coverage used this run's own two SimpleCov entries only.

## Conflicts

- 2026-12-22: merged origin/main (7d1dca60, includes batch PR 411) into card/S2F-180-ssrf-guard-blocks-ipv4-compatible-ipv6 with a normal merge commit. Conflicted files: none (git merged cleanly; 0 hunks resolved by hand). Main side: PR 411 (test batch), already merged into this branch before; this side: block IPv4-compatible/translated IPv6 in the SSRF guard. Card specs: spec/services/public_page_fetcher_spec.rb 77 examples, 0 failures. `bin/verify --fast`: pass. Pushed.
- Catch-up: clean (old base 7eb2772a, old head e6d455b5, new main 7d1dca60, new head e7a7b7f1).
- 2026-12-22 (2nd): merged origin/main (6410a451, includes PR 427) into card/S2F-180-ssrf-guard-blocks-ipv4-compatible-ipv6 with a normal merge commit. Conflicted files: none (0 hunks by hand). Card specs (public_page_fetcher, unfurl_link_job, requests/posts): 111 examples, 0 failures. Pushed; CI gate on 8807a350: green (completed success).
- Catch-up: clean (old base 7d1dca60, old head e7a7b7f1, new main 6410a451, new head 8807a350).
- Verdict: resolved

## Release
- 2026-12-22 releaser: squash-merged PR 417 (head 8807a350) at 22:23:11Z, merge commit 87f9f6b296f01441b917320ab5036e1f4314d8a1.
- Rollback target, read before the merge: Heroku v274, commit d7f2b7ebad7cf9ffb941a9621676a42e13bebb22.
- This release also carries PR 427 (S2F-170, merge 6410a451, merged 20:48Z), which was never deployed: its CI gate on main failed because XCUITest got no macOS runner (run cancelled; XCUITest had passed on 427's head 2d7a3a66). v274 is the rollback target for both, and a rollback removes both.
- Release freeze exception, this one merge only: Scott chose "Yes, merge it this once" on "Let the next small fix restart the held release?" (2026-12-22T21:52:41Z, cmsg_01ErdCEEGtSodn3Y1de8JAXjNJFFhGeiQxxYTnohrdJJaL), as relayed by the orchestrator.
- Daily release cap: lifted by Scott for 2026-12-22 (12:47Z).
- 2026-12-22 release-watcher: CI gate on 87f9f6b2 success (22:25:25Z, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51185542255). Heroku released v275 at 22:26:49Z (previous v274, d7f2b7eb).
- Post-deploy gate: failure (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51186337065). `bin/post-deploy-check` healthy (26 checks); Playwright 71 passed, 1 failed on the first run and its retry: `e2e/pages.spec.ts:301` "switching the privacy signal on reloads the next page once" (PR 427, S2F-170). Its last step (guest with DNT, "Get started" to `/`) expected an ordinary Turbo visit and got a new document. Cause not established. The other analytics-signal tests passed; no S2F-180 behaviour failed. Not re-run.
- Undo: `bin/release-watch rollback 274` at 22:30:20Z, now Heroku v276 (d7f2b7eb, confirmed current). Both PR 417 and PR 427 are out of production, so the SSRF guard gap (I-118) is open there again. No flag, no migration.
- Sentry: healthy, no reasons, one window since 22:26:49Z, ended 22:39:29Z (5 checks); it covers v275 (about 3.5 minutes) and then v276. Not watched for the full 30 minutes because v275 was withdrawn.
- Gate on the restored release: not run. `gh workflow run smoke.yml` returned HTTP 403 from this session; needs Scott, Actions tab, with expected_revision=d7f2b7ebad7cf9ffb941a9621676a42e13bebb22 and wait_minutes=5.
- `main` (87f9f6b2) holds code production does not run: the next merge to `main` deploys both changes again.
- Fix idea: I-128 (release attempt 1).
- Status: rolled_back

- 2026-12-23: re-released with PR 434 (fix for the 427 browser test) as v277 (27ad1470), live 23:55:21Z 12-22; post-deploy gate passed (run 51202687671), Sentry healthy to 00:27Z. Also in v278 (a290526f, gate run 51233435699).
