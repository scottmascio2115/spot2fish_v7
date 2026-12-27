# Blog notes: "Test everything, even your app configurations"

Scott asked for this post on 2026-12-21 (18:30Z). These notes collect material from the test-suite loop run (cards S2F-120..138) as it happens. The post itself is still to be written.

## The story in one line
We pointed the agent loop at our own test suite instead of a feature. It wrote specs for production, test and development config and for every environment variable the app reads. Along the way it found real bugs, including bugs in the app itself.

## What we tested that most apps don't
- **Each environment boots in a child process and is asserted on** (`spec/support/boot_probe.rb`, S2F-120/121/122/124). Production mode is checked for mail host, SMTP, JSON vs plain logs, log level, cache, queue adapter, storage, SSL and allowed hosts.
- **An env-var inventory** (S2F-123): `docs/env_vars.yml` lists every variable the code reads, with names and meanings only (never values). A spec scans the code and fails when the code and the list disagree, in either direction. It even catches indirect reads such as `ENV[qa_name]`.
- **Set / unset / blank / mistyped tests** for boot-time vars (Sentry, queue, Puma, DB name, cable) and runtime keys (CAPTCHA, Google, APNs, YouTube) (S2F-124/125). A known gap is pinned as a positive expectation labelled "known gap", not left pending, so fixing it flips a test.
- **Mutation-style proof**: each new test was shown to fail when the code it guards was broken by hand ("red first").

## What the tests found
- **Config bugs:**
  - A blank `TURNSTILE_SECRET_KEY` silently turns the sign-up CAPTCHA off, even when credentials hold a key. A blank `GOOGLE_KEY` renders Maps with an empty key. (I-097)
  - A non-numeric `SOLID_QUEUE_SHUTDOWN_TIMEOUT` becomes a 0-second shutdown.
  - `SENTRY_TRACES_SAMPLE_RATE` has no range check: "abc" becomes 0, and "10" is accepted.
  - A non-numeric `JOB_CONCURRENCY` reaches queue.yml as a string. (I-098)
  - `SOLID_QUEUE_IN_DEV=0` still turns the dev queue on.
  - An empty `TEST_DATABASE_NAME` leaves the database unnamed.
  - `PORT=70000` passes config load and only fails at bind.
  - production.rb sets `raise_delivery_errors` twice (false, then true).
  - Mail links fall back to a hard-coded host when `APP_HOST` is unset (open question for Scott).
- **App bugs found by the new journeys and specs:**
  - The goodbye flash after deleting an account was lost: a turbo-tracked script in only one layout forced a full reload. Fixed and shipped (S2F-136, v253).
  - The feed leaked a blocked angler's posts through a friend's recast, through follows that outlived a block, and through smoke-test accounts. `#hydrate` doesn't re-check privacy mid-scroll. Fixed and shipped (S2F-137, S2F-138).
  - Discover hides blocked anglers in one direction only (I-100).
  - The trip page runs N+1 queries once a trip has 2+ spots (I-095).
  - Deleting a catch, spot or trip asks for no confirmation (I-096).

## Fixes (from the config tests, all shipped)
- S2F-140 (PR 396): `lib/env_number.rb` parses numeric env vars strictly; a bad value falls back to the default with a boot warning that names the variable, never the value. QA proved it on real boots:
  - With `SOLID_QUEUE_SHUTDOWN_TIMEOUT=abc`, Puma now waits 15 s for running jobs on SIGTERM; before the fix it waited 0 s, killing jobs mid-flight on every deploy.
  - A blank `JOB_THREADS` rendered `threads: nil` in queue.yml and a DB pool of 8 instead of 11.
  - `SENTRY_TRACES_SAMPLE_RATE=10` now falls back to 0.1 instead of being clamped to 1.0. Clamping would trace every request and burn Sentry quota, so even a "safe" fix needs a cost check.
- S2F-141 (PR 395): device tokens are capped at 200 characters; an overlong one gets a clean 422 instead of an exception that reached Sentry.
- S2F-139: a blank CAPTCHA or Maps key counts as unset, so credentials win. Shipped.
- Lesson: pin a known gap as a passing test labelled "known gap". The fix PR then flips that test, and the diff shows the behaviour change in one line.

## Second discovery pass (2026-12-22): "100% covered" is not "tested"
- `config/initializers/rack_attack.rb` reported 100% line coverage, yet 16 of its 18 throttles had no spec that ever tripped them. That includes the Skipper per-IP (15/hour) and global (60/min) limits that cap AI spend. S2F-143 (PR 399) adds 429 specs and a guard spec that reads `Rack::Attack.throttles.keys` and fails when any throttle name appears in no spec.
- The SSRF guard for link previews had 100% line and branch coverage, but 22 mutants survived. One survivor was a real gap: IPv4-compatible IPv6 (`::127.0.0.1`) gets past the blocklist. Scott approved the fix and it shipped (S2F-180, v277).
- The photo GPS scrubber let 70 of 173 mutants through. Worse, when the scrub raised an error, the upload was kept with its GPS intact and nothing retried. S2F-145 (PR 400) queues a retried re-scrub. A resized JPEG variant also kept all 6 GPS tags, so the variants are discarded too.
- Lesson: coverage tells you a line ran, not that a test would notice it being wrong. Mutation testing and "is every config entry exercised" guards catch what coverage can't.

## Why it matters (angles for the post)
- Config is code that runs once, at boot, in production, where you can't step through it. A typo there fails silently or takes the app down.
- "Blank" is a value. Most config bugs we found were blank or mistyped values being treated as "set".
- An inventory turns "which env vars does prod need?" from tribal knowledge into a failing test.
- Pinning known gaps as passing tests, labelled, keeps the suite green and honest at once.
- The agent loop treated tests as cards like any feature: review, QA, risk score, one release at a time, and a 30-minute production watch after each.

## The gate is config too (2026-12-23/24)
- The CI gate itself has config that can be wrong. The runtime smoke check allowed only certain Sentry item types, and the app's own 10-minute cron check-in, landing mid-run, turned main red and froze every release for 5 hours (S2F-188 taught it to accept check-ins, and nothing else).
- Dependency advisories are config drift you don't write: new bootsnap and rdoc advisories turned every branch's bundle-audit red overnight, with no code change (S2F-187, and rdoc shipped with the blog post PR).
- CI service images come from Docker Hub. Twice a "denied" pull reddened a job before any test ran (idea I-167: mirror the images).
- New-year bug: a date-relative e2e test broke at midnight UTC on Dec 22 because the phone date picker could not pick a date in the next year (S2F-185). Only the test was wrong; anglers were fine.

## Numbers (final, 2026-12-27)
- 40 cards (S2F-120..189): every one released except S2F-189, which was superseded (its rdoc bump shipped inside the blog PR). The last, S2F-182 (faster account deletion), went out as v315 on 12-26.
- 58 new spec/test files on main since Dec 21 (RSpec, Playwright, Vitest).
- Production went from v252 to v321 (12-27, the last open PRs from every thread released) over the run with zero rollbacks of test-suite work; the one rollback (v275) was another thread's analytics change, caught by the new post-deploy browser test.
- Bugs found by tests: 3 real app bugs (goodbye flash, feed block leak, photo GPS kept on a failed scrub), 1 security gap (IPv4-compatible IPv6 past the SSRF guard), 9 config bugs.
