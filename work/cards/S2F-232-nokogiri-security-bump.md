---
id: S2F-232
title: The security check passes again (nokogiri 1.19.8)
status: released
idea: I-270
branch: card/S2F-232-nokogiri-security-bump
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 489
---

## Why
bundle-audit reports three High advisories against nokogiri 1.19.7, all fixed in 1.19.8: GHSA-gqcm-cgjr-rj43 (excessive memory use in `Nokogiri::HTML5`), GHSA-6hw9-9f4r-6qjx and GHSA-m2m9-x8hc-cr69 (entity expansion, JRuby only, so not us). It now fails on every branch and blocks every merge, so this ships before any other card.

## Acceptance criteria
1. Given the current advisory database, bundle-audit reports no vulnerabilities.
   Verify: `bin/bundle-audit check --update` (CI job "Brakeman + bundle-audit"); exits 1 before the bump, 0 after
2. Link cards still get their title, description and image from the linked page.
   Verify: unit: `spec/jobs/unfurl_link_job_spec.rb`, `spec/jobs/unfurl_link_job_fetch_spec.rb`
3. Skipper replies and blog posts still render their formatting, and unsafe HTML is still removed.
   Verify: unit: `spec/helpers/ai_helper_spec.rb` · integration: `spec/requests/blog_spec.rb`

## Design decisions
- nokogiri to 1.19.8 and nothing else, not 1.20.0: this is the smallest version that fixes all three advisories.
- `Gemfile.lock` only. nokogiri is a transitive dependency, so add no `Gemfile` line.
- Use `bundle lock --update nokogiri --conservative --patch`. The diff is six lines: the source gem and the five platform gems. Any other changed line is a mistake.
- Never ignore an advisory, and change no gate or threshold.
- No new spec: the failing audit is the red step, and the specs above already cover our use of the gem.

## Out of scope
- nokogiri 1.20.0 and other gem updates.
- Changes to `UnfurlLinkJob` or the sanitizing helpers.

## Notes for the developer
- `source /tmp/env.sh` before Ruby, then `bundle install` to load the new gem before running specs.
- Our use: `app/jobs/unfurl_link_job.rb` parses fetched pages with `Nokogiri::HTML`; `app/helpers/ai_helper.rb` and `app/helpers/blog_helper.rb` call Rails' `sanitize`.
- It is a native gem that runs in production: the full suite and `runtime-smoke.yml` in CI are the proof that it loads.
- `bin/verify --fast` maps no specs to a lockfile change, so run the named specs yourself.
- Invariants (spot privacy, feed seed/anchor, Skipper caps, N+1, `ensure_eula!`): none touched.

## Log
- 2026-12-28 refiner: created from I-260
- 2026-12-28 judge: approve (gate 1 round 1): ships first; the named command changes exactly six lockfile lines, and the audit is clean on that lockfile

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/489, head `5cb5277f5593b17ead61f5ce42cb4f360e287d22`

- Quick checks, 2026-12-28: `bin/verify --fast`, `bin/lint` and `bin/tests-accompany-code --base origin/main` pass. `--fast` maps no specs to a lockfile change, so the four named spec files were run directly: 92 examples, 0 failures on nokogiri 1.19.8.
- `CI gate`: still running at hand-off, not yet seen green.
- Red first: `bin/bundle-audit check --update` -> exit 1, "Vulnerabilities found!" (nokogiri 1.19.7: GHSA-6hw9-9f4r-6qjx, GHSA-gqcm-cgjr-rj43, GHSA-m2m9-x8hc-cr69). After the bump: exit 0, "No vulnerabilities found".
- No separate failing-test commit, because the card asks for no new spec.
- `bin/e2e`: not run, no e2e specs added.
- Files changed: `Gemfile.lock` only, six lines (source gem and five platform gems).
- For the reviewer: only the x86_64-linux-gnu gem was loaded here. The full suite and `runtime-smoke.yml` in CI are the proof for production mode.

## Review
Verdict: approve

Round 1 (2026-12-28): head `5cb5277f5593b17ead61f5ce42cb4f360e287d22` on main `b3502a5355f4bd916fe5d63020d1e8d6dd029d59`. `CI gate` on 5cb5277f: success (Brakeman + bundle-audit, both RSpec legs, Runtime smoke, Production boot, Heroku buildpacks and Playwright e2e included).

Findings: none blocking.

**The diff:** `Gemfile.lock` only, the six nokogiri version lines the card names (source gem and five platform gems), 1.19.7 to 1.19.8. No dependency line, other gem, ignore entry or gate changed. All six gem files exist on RubyGems.

**Criteria, re-run by the reviewer:**
1. `bin/bundle-audit` against the updated advisory database (commit 7737a8ab): main's lockfile exits 1 with exactly the three advisories in the card, each solved by `>= 1.19.8`; the branch exits 0.
2. and 3. The four named spec files pass with nokogiri 1.19.8 loaded (92 examples, 0 failures). They guard against a regression, so they pass before the bump too.

**Test-first:** no failing-test commit and no new spec, as the card decides. The failing audit is the red step and was reproduced above. Nothing a person would notice changes, so no e2e test is needed.

Optional:
1. The PR text ends with a different attribution footer from the one in the shared run notes.

Review-only principles: 1 n/a, 2 n/a, 3 ok (no check disabled, no advisory ignored), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 n/a (no new test; the audit was seen failing before and passing after), 10 n/a, 11 n/a, 12 ok (PR text carries only the house attribution header).

## QA
Round 1 (2026-12-28): head `5cb5277f5593b17ead61f5ce42cb4f360e287d22`, nokogiri 1.19.8 (x86_64-linux-gnu) confirmed loaded.

| Criterion | Result | Evidence |
|---|---|---|
| 1. Audit is clean | pass | `bin/bundle-audit check --update` (database 7737a8ab, 1,630 advisories): exit 0. Main's lockfile against the same database: exit 1, only the three advisories in the card. CI job "Brakeman + bundle-audit" green. |
| 2. Link cards | pass | `unfurl_link_job_spec.rb` and `unfurl_link_job_fetch_spec.rb` pass. `Nokogiri::HTML` returned the same titles and meta tags on 1.19.7 and 1.19.8 for five pages, including unclosed, empty and invalid-byte input. |
| 3. Formatting kept, unsafe HTML removed | pass | `ai_helper_spec.rb` and `blog_spec.rb` pass. With both helpers' tag lists, sanitizer output was identical on 1.19.7 and 1.19.8 for 11 snippets (script, onerror, javascript: links, svg/math, unclosed tags) and all 8 files in `content/blog/`. |

- Specs: the four named files, 92 examples, 0 failures, on the real clock and on each `SPEC_CLOCK` of utc-midnight, month-end, year-end and leap-day.
- The fix works through the sanitizer the app uses: an 8 KB hostile page took 1,153 MB on 1.19.7; 1.19.8 refuses it with `ArgumentError` at 48 MB.
- Do the specs notice a break: with `sanitize` bypassed at run time, `blog_spec.rb:34` fails, but all of `ai_helper_spec.rb` still passes, because Redcarpet has already dropped raw HTML. Not blocking: the gap is older than this card and the output comparison covers this bump. Possible follow-up: an example that fails when Skipper's `sanitize` call is removed.
- Quick checks: `bin/verify --fast` passes. `bin/spec-for Gemfile.lock` maps no specs, so the named files were run directly. `CI gate`, `Tests accompany code`, the mutation checks, `Runtime smoke` and `Production boot` are green on this head.
- Not run by QA: the app in a browser (no UI change; Playwright e2e is green in CI), and the arm and macOS gems. No flag, not iOS.
- No tests added and nothing pushed, so the head is unchanged.

Verdict: pass

## Risk
Verdict: auto_merge

Round 1 (2026-12-28): head `5cb5277f5593b17ead61f5ce42cb4f360e287d22` against main `b3502a5355f4bd916fe5d63020d1e8d6dd029d59`.

- Tier: low. Structural points: 10 (dependencies, +10, `Gemfile.lock`). 1 file, 12 changed lines.
- Changed-line coverage: 100% by the script, but 0 of 0 executable lines, so it says nothing about the gem; the tier needs 80%. The evidence for the bump is the suite and CI below.
- Gaps: none.
- Hard stops: none.
- `CI gate`: success on this head; no check run failed (the skipped ones are "Already passed on its pull request?").
- Local specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, system specs cannot start Chrome here): 7318 examples, 0 failures, 64 pending; line coverage 98.39% overall. System specs rely on `CI gate` ("RSpec (system)" green on this head). The pending list includes Azurite storage specs (not reachable here); "Storage specs (Azurite)" is green in CI.
- Sanity check: not raised. The diff is only the six nokogiri version lines (1.19.7 to 1.19.8), and the script's verdict (exit 0) stands. This is a native gem in production; "Runtime smoke", "Production boot" and "Heroku buildpacks build, release and web" are green on this head.
- 2026-12-28 releaser: NOT merged. Every pre-merge check passed on `5cb5277f`, but auto mode's classifier denied the merge call ([Destructive or Unwanted Actions]). Not retried.

## Release
2026-12-28: Scott merged PR 489 himself at 15:49:04Z (`4fefbbdf12ec5cdd83c9d86e15f073f3058d1c57`, a merge commit). The releaser made no merge call this time.

- Previous release, the rollback target: v327, `b3502a5355f4bd916fe5d63020d1e8d6dd029d59` (`bin/release-watch current` at 15:49Z, still live).
- One release with PR 495 (`94029ac27f791ee0dd8f29edb30f04094418030a`, blog path cards, merged by Scott at 15:48Z): one watch, and rolling back to v327 undoes both.
- No catch-up: 489 went in without first being brought up to date with 495. They share no file (489 is `Gemfile.lock` only), so main's CI on `4fefbbdf`, which Heroku waits for, is what tests them together.
- `4fefbbdf` differs from `94029ac2` only in `Gemfile.lock` (the six nokogiri lines).
- CI on main was still running when this was written. Next: release-watcher on `4fefbbdf`.

Release watcher, 2026-12-28:

- Heroku: v328, commit `4fefbbdf12ec5cdd83c9d86e15f073f3058d1c57`, live 16:23:39Z; previous v327 (`b3502a5355f4bd916fe5d63020d1e8d6dd029d59`). `94029ac2` was not released alone: v327 stayed live until v328, which carries PR 495 and PR 489.
- CI on `4fefbbdf`: `CI gate` success 16:22:10Z; no failed job. The wait was mostly the macOS `iOS UI` run (finished about 16:21Z); live 34.6 minutes after the merge, inside the 35.
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/52336177164 (curl checks and Playwright smoke).
- Sentry watch, `--since 2026-12-28T16:23:39Z`, foreground windows: healthy at 16:34:22Z (6 checks), 16:42:36Z (5), 16:50:44Z (5), 16:54:50Z (3). No reasons. Covers the 30 minutes.
- This watch is weak evidence: I-163 (Sentry has received no error events since 2026-12-17) is open in `work/ideas.md`, and a quiet watch does not show that errors would have arrived. It was not tested here.
- `monitor.yml`: latest run 2026-12-27 17:29Z (green), before this release, so it says nothing about it.
- Undone: nothing. No flag. No new idea.

Status: released
