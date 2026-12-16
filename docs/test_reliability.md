# Test reliability

Pull requests here are merged on a green CI run with no human check. That only works if a red check always means a real problem and a green one always means the tests ran. This page holds the rules that keep it that way, how to reproduce and bisect a CI failure, and the table of known flaky tests.

## Rules

1. **No fixed sleeps.** Wait for the condition: a Capybara matcher, a Playwright `expect`, `waitForNonExistence`, a bounded poll. A sleep is allowed only where the wait is itself the point (proving that nothing happens, a timing trap under test, the interval of a bounded poll), and then it carries a comment: `sleep-ok: <reason>`.
2. **No unexplained retries.** A retry turns a flaky test into a green run. Fix the cause. A retry may stay only when the cause is outside the repository; it then carries `retry-ok: <reason>`, and the run must report every time it retried (see [Retries](#retries)).
3. **No test switched off without a reason.** `skip`, `pending`, `xit`, `xdescribe`, `test.skip`, `test.fixme`, `XCTSkip` and their relatives need a comment on the same line or directly above: `test-off: <reason> | tracking: <where the test runs instead, or the card or PR that turns it back on>`. Both halves are required.
4. **No focused tests, ever.** `fit`, `fdescribe`, `:focus`, `test.only` narrow the run to one test while the check stays green. No comment makes them acceptable.
5. **Random order, always.** RSpec runs in random order with the seed printed (`spec/support/suite_order.rb`). `--order defined` is refused in CI. A fixed order needs `order-ok: <reason>`.
6. **Never fix a flaky test by deleting it, skipping it, retrying it or adding a sleep.** Find the cause. If the test exposed a real race in the app, fix the app and say so in the pull request.
7. **The suite passes at any time, in any time zone.** No test may depend on the wall clock being far from midnight, a month end or a leap day, or on the machine being in UTC. Freeze or move the clock inside the example (`travel_to`), and derive expected values from the same clock the code under test reads.
8. **System specs talk to the app and nothing else.** The browser resolves no other host (`spec/support/capybara.rb`): no fonts, map tiles or embeds. Do not assert on them, and do not wait for them.
9. **Counting throttled requests? Pin the window.** Rack::Attack counts in windows aligned to the clock, so a burst that straddles :00, :20 or :40 never reaches its limit. Request specs that count attempts include the shared context `'at the start of a throttle window'` (`spec/support/throttle_window.rb`).

Rules 1 to 5 are enforced by `bin/test-hygiene` (the Lint workflow's `ERB lint + migration guard + test hygiene` job, and the spec `spec/test_reliability/hygiene_spec.rb`, which also scans the repository). It reads `spec/`, `e2e/`, the Vitest files, the Swift test targets, `bin/` and the workflows.

## Reproducing a CI failure

A failing RSpec run prints the command that repeats it, under the failures and in the job summary:

```
Reproduce this run (same files, same order, seed 4711):
  bundle exec rspec --exclude-pattern spec/system/\*\*/\*_spec.rb --profile 15 --seed 4711
```

The seed fixes the order of the examples and Ruby's own randomness (`rand`, `shuffle`, `sample`), so the run repeats down to the random values it drew. If the run had a moved clock or a time zone, the line starts with them (`TZ=... SPEC_CLOCK=...`).

Locally, name the files instead of running everything: the failing spec file plus the files that ran before it in the CI log, with the same `--seed`.

- **Passes alone, fails in the run:** order dependence. Bisect it (next section).
- **Fails alone with that seed:** the random values matter. Read what the example draws.
- **Passes with the same seed and files:** timing. For a system spec, look at the screenshot artifact and for an assertion that does not wait; for a request spec, look for the wall clock (rule 7) and run it with `SPEC_CLOCK`.

`SPEC_CLOCK` runs Ruby as if the suite had started at another moment, with the clock still ticking (`spec/support/suite_clock.rb`): an ISO 8601 time, or `utc-midnight`, `month-end`, `year-end`, `leap-day`, each one minute before that boundary. Non-system specs only: a browser keeps real time.

```bash
SPEC_CLOCK=utc-midnight bundle exec rspec spec/models/catch_spec.rb
SPEC_CLOCK=2028-02-29T23:59:30Z TZ=Pacific/Kiritimati bundle exec rspec spec/requests/feed_spec.rb
```

Playwright: `npx playwright test e2e/journeys.spec.ts -g "part of the title" --repeat-each 5 --retries=0` against a locally booted app (see `e2e/` and the `e2e` job in `ci.yml` for the boot).

To repeat anything and compare the runs:

```bash
bin/flake-detect rspec --runs 5 -- spec/system/profile_edit_spec.rb
bin/flake-detect rspec --runs 4 --clocks utc-midnight,month-end,year-end,leap-day -- spec/requests/catches_spec.rb
```

## Bisecting order dependence

```bash
bundle exec rspec <the files of the failing run> --seed 4711 --bisect
```

RSpec reruns smaller and smaller subsets and prints the minimal command: usually one example that leaks state and the one that trips over it. Then look in the first for what outlives it:

- a constant, class variable or memoised value changed and not restored (`stub_const` restores itself; plain assignment does not);
- `Rails.configuration`, `Rails.application.config.x`, `ENV`, `Current`, `I18n.locale`, `Time.zone` changed outside an `around` with `ensure`;
- `travel_to` without a block and without `travel_back` (use the block form);
- a cache or the Rack::Attack store swapped and not put back, or counters left in it;
- a library-wide setting (`InvisibleCaptcha.timestamp_enabled`, `ActionMailer::Base.perform_deliveries`, `Capybara.default_max_wait_time`) "restored" to a value that is not the suite's own: save the old value and put that back;
- rows written outside the wrapping transaction (`:without_transaction`, `before(:all)`, a thread or a job with its own connection);
- files left in `tmp/`, a port still bound, a browser session not reset.

Fix the leak in the example that causes it, not by ordering the victim after it.

## Standing detection

| What | Where | Catches |
| --- | --- | --- |
| Random order, printed seed, reproduce command | every RSpec run (`spec/support/suite_order.rb`) | order dependence, as soon as an order exposes it |
| `ERB lint + migration guard + test hygiene` (Lint) | every pull request and push to main | focused tests; skips, sleeps, retries and fixed order without a reason |
| `Flake detection` | nightly, on demand (`workflow_dispatch`), and on pull requests that change the detector | see below |

`Flake detection` (`.github/workflows/flake-detection.yml`, `bin/flake-detect`) runs:

- the RSpec non-system leg five times with five seeds: once on the real clock, then started one minute before midnight UTC, a month end, a year end and the end of 29 February, in five different time zones;
- the RSpec system leg twice with two seeds, in two time zones;
- every Playwright test twice in one invocation with retries off.

A test that fails in some runs and passes in others is listed in the job summary as flaky, with the seed, clock and time zone of every run it failed in and the command that repeats that run. A test that fails in every run is listed as broken. Either fails the workflow.

What it does not catch: a flake rarer than about one run in ten (it will take several nights to show); the iOS suites (macOS minutes; `ios-ui.yml` keeps its own retry report); problems that only exist against a deployed app (the scheduled production smoke run); a system spec that depends on the wall clock (the moved clock is for non-system specs); and failures of the infrastructure itself, which show as a broken run, not as a flaky test.

When it goes red: add a row to the table below, find the cause with the commands above, fix it, and note the fix in the row. Do not rerun it until it is green and move on.

## Retries

Every retry in the test tooling, and why it is still there. None of them retries an RSpec example.

| Retry | Where | Why it stays | How a retry is reported |
| --- | --- | --- | --- |
| Browser startup, up to 3 attempts | `spec/support/browser_startup.rb` | A hosted runner's Chrome occasionally comes up unresponsive. This restarts the browser process before any example has used it. | Warning annotation and a job-summary section, plus a line in the log |
| Playwright `retries: 1`, only against a deployed app | `playwright.config.ts` | The scheduled smoke run crosses the public internet; one dropped connection is not a finding. Against the app booted in CI retries are 0. | `e2e/support/retry-reporter.ts`: warning annotation, job-summary section, log line |
| `xcodebuild -retry-tests-on-failure -test-iterations 2` | `bin/ios-test` (full suite only) | Hosted macOS runners vary several-fold in speed; the waits are sized for the slowest seen, and a slower one is outside the repository. | `bin/ios-test` prints every test that needed its second attempt, as a warning annotation and in the job summary |
| `bin/ci-retry`, up to 3 attempts | network steps of the workflows only (apt, browser and tool downloads) | A package mirror or download host having a bad moment says nothing about the commit. Never wraps a test, a build or a migration. | A line in the log per failed attempt and a warning annotation on the run |

Removed: Playwright's retry in the CI `e2e` job (it was `retries: 1` everywhere). A test that passes only the second time against a server on the same machine is a bug to fix.

Not test retries, and left alone: service-container health checks (`--health-retries`), Sentry and job retry policies under test, and the bounded waits for a server or a simulator to come up.

## Known flaky tests

Measured from the Actions history (1,468 runs, 2026-06-21 to 2026-12-11; CI was not running between mid-July and December), plus what random order and the first runs of the detector found. "Flaky" here means it failed on a commit and passed on a re-run or on an identical tree, or failed on more than one unrelated branch.

| Test or job | Failures | Branches | Message | First / last seen | Cause | Status |
| --- | --- | --- | --- | --- | --- | --- |
| `spec/requests/trophy_card_query_growth_spec.rb` (profile timeline, Catches tab) | 4 | 4 (3 passed on re-run) | `queries grew with the data: 27 at N, 28 at 2N` | 2026-12-11 | The count of statements that reached the database depended on whether a repeated preload hit Rails' query cache, which depends on the row order of an unordered `SELECT`. | Fixed: the query-growth helper counts statements asked for, cache hits included (`spec/support/query_counter.rb`) |
| `spec/system/ai_chat_spec.rb`, first system examples of a run | 2 (1 run, passed on re-run) | 1 | `Net::ReadTimeout with #<TCPSocket:(closed)>` | 2026-12-11 | A fresh Chrome on the runner came up unresponsive; the first WebDriver commands sat in a 120 s timeout. | Fixed: `spec/support/browser_startup.rb` starts the browser up front under a short timeout and replaces it; reported when it does |
| `spec/system/profile_edit_spec.rb` "clears every fishing style" | 1 | 1 | `expected ["Fly", "Kayak"].empty? to be truthy` | 2026-12-11 | The spec read the database before the form submission had finished. | Fixed: waits for the redirect before reloading the record |
| iOS UI: `AuthAndTabsUITests`, `GeolocationUITests`, `QuickSpotMarkUITests`, `SpotCreationUITests`, `PhotoPickerUITests`, `PublicMapUITests` | 9 jobs | 6 | `sign-in page never showed the dev quick-login button`, `feed never rendered after quick login` | 2026-12-11 | Third-party font hosts stalling inside the simulator blocked the script bundle; launches slower than the 30 s waits. | Fixed in #214: third-party origins refused in UI-test runs, launch-sized waits |
| iOS UI, after #214: the first test of the run (`AuthAndTabsUITests.testQuickLoginThenSweepEveryTab`), both attempts | 1 job (2 attempts) | 1 (main) | `feed never rendered after quick login` | 2026-12-12 | The tap on the quick-login button was synthesized and the button highlighted, but no `POST /dev/login` ever reached the server. On the cold runner the touch was delivered as a 161–175 ms press (every tap that worked in the same run: 61–84 ms). WebKit gives a press that long to its highlight recognizer, which asks the page what is under the finger as it begins and clicks only if the answer is back when the finger lifts; the finger lifted 5 ms later, so there was no click. The helper took "tap sent" for "clicked" and waited 120 s for a feed that was not coming. | Fixed: `loginAsUser` holds the press 0.3 s (`Spot2fishUITestCase.deliberatePress`), clear of both the tap threshold and the long-press menu, and its failure message now says whether the sign-in page was still up. Not reproduced locally; the evidence is the simulator log archive in the failed run's result bundle. Other web taps keep `tap()`; give them `hold:` if one shows the same signature (button highlighted, no request) |
| iOS UI, after #214: six tests, eleven attempts, every test after the first sign-in of the run | 1 job | 1 | `feed never rendered after quick login` | 2026-12-12 | The first signed-in page asks for a push token, and the app answered by requesting notification permission. That prompt belongs to SpringBoard: it outlives the app process and covers every later launch. XCUITest's implicit alert handling usually dismisses it at the next tap; in this run it gave up (`Failed to construct element query matching interruption`, after 70 s) and the alert swallowed every tap for the rest of the run. | Fixed: under `--uitest-reset` the app does not ask (`PushTokenManager.skipsPermissionPrompt`); the page is told there is no token, as when a person declines. No UI test covers push |
| iOS: Swift unit tests | 1 | 1 (main) | `Unable to find a device matching the provided destination specifier` | 2026-12-11 | The simulator was looked up by name before the runtime was listed. | Fixed in #214: the harness resolves and boots the device by UDID |
| Every request spec that signs up (`registrations`, `password_minimum_length`, `hotwire_native`, `account_change_notifications`, `landing_and_chat_query_count`): 12 examples | failed in 4 of the first 5 randomly ordered runs | 1 (found by random order and the nightly detector) | `expected User.count to have changed by 1, but was changed by 0`, `422 expected but it was 302` | 2026-12-12 | Order dependence. `spec/requests/smoke_signup_spec.rb` "restored" `InvisibleCaptcha.timestamp_enabled` to `true` after each example; the suite runs with it `false`. Every sign-up posted after it in the same run was refused by the timing trap. File order had hidden it: nothing that signs up sorted after that file. | Fixed: the spec no longer touches the global |
| `spec/system/native_app_variant_spec.rb` "signs out from the More menu" (the click that missed about one time in five before the font wait) | 1 since the font wait | 1 | `expected "/menu" to equal "/users/sign_in"` | 2026-12-12 | A real layout shift in the app. Until the icon font arrives, each icon's name is laid out as text (127 to 150 px wide instead of 24), which wraps the rows; when the font lands the rows jump and the click lands beside the button. `document.fonts.ready` can resolve before the font is even requested, so waiting on it did not close the race. | Fixed in the app: icons are a fixed one-em box with or without the font (`base/_layout.scss`, `spec/system/icon_layout_spec.rb`). And the system-spec browser no longer resolves any host but the app (`spec/support/capybara.rb`), so no font, tile or embed can arrive late |
| Request specs that count throttled attempts (`login_throttle`, `signup_throttle`, `account_lockout`, `redis/rack_attack`) | 0 in history | n/a | `expected the response to have status code 429` | found by moving the clock | The burst straddled a Rack::Attack window boundary (:00, :20, :40): rare for one run, certain over enough of them. Reproduced by starting the clock a few seconds before a boundary with `SPEC_CLOCK`. | Fixed: shared context `'at the start of a throttle window'` |
| `e2e/journeys.spec.ts` "account security" (sixth sign-in refused) | 0 in history | n/a | sixth attempt not refused | found by reading | Same window boundary, against a real server whose clock cannot be moved. | Fixed: the step starts only when the current window has room for it (`insideOneThrottleWindow`) |
| `e2e/smoke.spec.ts` "a new angler signs up, confirms, signs in to the feed, and is removed again" | 1 run of `Flake detection` on this change (two copies of the test at once) | 1 | `expect(await confirmSignup(request, email)).toBe(204)`: received 404 | 2026-12-12 | Rows shared between parallel runs, and a real race in the app's smoke hook: the test's cleanup called `DELETE /smoke_test/signups`, which deleted every sign-up smoke account, including the one another run was half-way through checking. A scheduled smoke run overlapping a post-deploy one would do the same in production. | Fixed in the app: with an `email` the hook deletes that one account (a run removes its own); without one it deletes only accounts older than 30 minutes, which only a crashed run leaves behind |
| `e2e/journeys.spec.ts` "new angler: sign up, confirm, accept terms, tour, profile and avatar" [journeys-mobile] | 1 (passed on desktop in the same run, and on every other run of this change) | 1 | `expect(locator('#flash').filter({ hasText: /confirmation link has been sent/i })).toBeVisible()`: element(s) not found | 2026-12-12 | A race in the test, on the re-rendered form. The sign-up form is a full-page POST, so a refused submission comes back as a new page whose error text is visible as soon as the HTML is parsed, while the deferred `application` bundle that defines the Material fields may still be loading. `typeInto` clicked and typed into the not-yet-defined `md-outlined-text-field` hosts at once and the keystrokes were lost; nothing checked that they arrived. Probe (S2F-005): holding that bundle back for 2s after the first `POST /users` reproduced it on both viewports, every time, with the same `#flash` failure (password fields empty, terms click lost). The earlier screenshot (password empty, confirmation filled) is the same race ending part-way through the typing. | Fixed in the test (S2F-005): `typeInto` waits for the host's custom element to be defined, then checks the typed text is in the field and fails naming it (e.g. `user[password]`) if not; both sign-up tests wait for `domcontentloaded` after the refusal; `expectFlash` failures name the path, the `#flash` text and the form errors. Reproduction kept as the journey "sign-up: the second submission after a refused one is sent even when the re-rendered page's scripts are slow"; 10 repeats of both journeys, 0 failures |
| `e2e/smoke.spec.ts` "signing up > a new angler signs up, confirms, signs in to the feed, and is removed again", post-deploy gate of v136 (smoke.yml run 49080014542) | 2 of 2 tries (first try and retry 1) | 1 (main, b0ac961) | `expect(locator('#flash').filter({ hasText: /confirmation link has been sent/i })).toBeVisible()`: element(s) not found (`e2e/support/journey.ts:154`) | 2026-12-13 | Same symptom as the "new angler" journey row above, and the same race in the test: the second sign-up submission never left the browser. The gate keeps no screenshot or trace, so it could not be read directly; the release (S2F-004) was rolled back although its diff does not touch sign-up. | Fixed in the test by S2F-005 (same fix as the row above); a recurrence now fails at the field that lost its keystrokes, or prints what the page showed |
| `e2e/journeys.spec.ts` "spots: private stays private, public is fuzzed for everyone else, delete" [journeys-desktop], after the wait for the menu to close | 1 (PR #262, a change to admin views only) | 1 | `expect(locator('#spot_visibility')).toHaveJSProperty('value', 'public_spot')`: received `"private_spot"` | 2026-12-13 | The click on the option was lost while the select's menu was still animating open. When the menu opens upwards (the select near the bottom of the viewport), its items slide into place during the animation, so a click aimed at an option before the animation ends lands where it no longer is. Reproduced locally with the select scrolled to the bottom of the viewport and 4x CPU throttling: a click straight after opening selected nothing in 20 of 20 tries. | Superseded by the row below. The lost option click is fixed (`chooseOption` in `e2e/support/journey.ts` waits for the select's `opened` event, fired after the animations; used by the spots and trips journeys; same probe: 20 of 20 selected), but the journey then failed at the next step, Save |
| `e2e/journeys.spec.ts` "spots: private stays private, public is fuzzed for everyone else, delete" [journeys-desktop], at Save after choosing "Public" | 1 (`Flake detection` run 49332199945 on main) | 1 | `expected flash Spot was successfully updated. is not on the page`, `the page showed: path /spots/9/edit; #flash: none; form errors: none` (`journeys.spec.ts:279`) | 2026-12-14 | Not proven. The lead (S2F-043) was that the wait `md-menu.open === false` passes when the close animation starts, not when it ends (true: `beforeClose` sets `open = false`, and `closed` fires about 150 ms later), and that a Save click during the animation is lost. Measurement disproved it: with every event logged in the page, at 1x, 4x and 6x CPU throttling, with the select where the page puts it and scrolled to the bottom of the viewport, at both viewports, and in a sweep clicking Save 0 to 160 ms after `closing`, every click submitted (`submit`, then `turbo:submit-start` within 15 ms), including clicks made during the animation. Where the closing menu covers Save (desktop: menu 536 to 720 px, Save 644 to 684 px), Playwright's hit-target check holds the click until it no longer does. The run's trace could not be read (its artifact host is not reachable from the agent) and the CI server log is not kept, so whether the click sent no request or the request got no answer is not known. | Open, instrumented: the journey's Save goes through `submitForm` (`e2e/support/journey.ts`), which fails at the click when no `turbo:submit-start` follows ("the Save click did not submit the form", whether the `submit` event fired, the fields the browser found invalid, then the `expectFlash` page summary), and never clicks twice. A recurrence now tells a click that sent nothing from a request that got no answer. Probe journey "spots: Save straight after choosing a visibility submits the form even when the menu is still closing" (4x CPU throttling, select at the bottom of the viewport): 40 of 40 before and after; the journey, `--repeat-each 20` on both projects: 40 of 40 before and after; the whole journey file twice over (as `Flake detection` runs it), 4 workers: the spots journey, the probe and the self-test passed every time |
| Onboarding tour walk (`spec/system/onboarding_tour_spec.rb`, first journey in `e2e/journeys.spec.ts`) | 0 in history | n/a | a step read or clicked twice | found by reading | A fixed sleep between steps stood in for "the next step is showing". | Fixed: waits for a step whose title has not been walked yet |
| Onboarding tour walk, after the sleep was removed: `spec/system/onboarding_tour_spec.rb` [mobile] | 1 of 2 runs of `Flake detection` on this change | 1 | `Unable to find visible css ".shepherd-element .shepherd-title" that also matches the custom filter block` | 2026-12-12 | The failure screenshot shows the "Your feed" step still up, flipped above its target: the pointer click on Next had no effect. A step is shown first and positioned after, so a click aimed at where the button was can land on the overlay. Inferred from the screenshot, not reproduced locally. | Fixed: the spec presses the step's button from the keyboard, which does not depend on where the step is. Six local runs, 0 failed |
| `spec/migrations/join_table_constraints_spec.rb` (8 examples), `spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb` (2) | 3 of 5 runs of `Flake detection` on this change | 1 | `expected "" to include "spot_trips: removed 2 row(s) with a NULL spot_id"` | 2026-12-12 | Order dependence: `normalize_legacy_spot_state_codes_spec` set `migration.verbose = false`, which is one setting for every migration in the process, so any migration spec that ran after it read empty output. Reproduced with the three files in that order: 9 failures. | Fixed: that spec uses `suppress_messages`, which restores the setting. Same order: 0 failures |
| `spec/migrations/normalize_legacy_spot_state_codes_spec.rb` "changes nothing on a rewritten row but state and updated_at" | 4 of 5 runs of `Flake detection` on this change (every run with a moved clock) | 1 | `expected: > 2026-12-12 23:59:13` | 2026-12-12 | The migration stamps rows with the database's `NOW()`; the spec compared that with Ruby's clock. They only disagree when the two clocks do, which the moved suite clock makes happen on purpose. | Fixed: the spec compares with the database's clock |
| `spec/sentry/error_context_spec.rb` "keeps the position of a 'near me' search out of an error's breadcrumbs" | every randomly ordered full run on this change (the CI leg and 5 of 5 detector runs); never on main, which ran in file order | 1 | `expected [...] to include (a string including "ll_to_earth(?, ?)")` | 2026-12-12 | Order dependence: after a traced example, `spec/support/sentry_capture.rb` called the SDK's `unsubscribe_tracing_events`, which unsubscribes by event name and so removes every other subscriber to `sql.active_record` and the other traced events (the breadcrumb logger, Rails' log subscribers) for the rest of the process. Reproduced with three seeds on a 260-example subset. | Fixed: the recorders stay subscribed (they do nothing outside a transaction). Same three seeds: 0 failures |
| The "this value appears nowhere in what was sent" checks on short numbers: `spec/sentry/call_sites_spec.rb:81` (`4242`), `spec/sentry/error_context_spec.rb:139` and `:149` and `spec/sentry/job_reporting_spec.rb:65` (`7781`), and `8841`, `8842`, `7719` in the same files | 4 reported (1 on main, 3 on one pull request, each passed on re-run) | 2 | `expected "..." not to include "7781"` | 2026-12-12 | The payload holds random event ids, trace ids, job ids, process ids and timestamps; four digits turn up in one of them by chance. | Fixed for the family: the checks search for the words around the number (`secret note`, `Private title`, `private name`), the one numeric argument is eighteen digits, and `everything_sent` now raises when asked whether it includes a number shorter than twelve digits, so the pattern cannot come back |

### Not flaky tests: infrastructure and external causes

These made checks red on commits that had nothing to do with them. None is fixed by changing a test.

| Job | Failures | Message | First / last seen | Cause | Status |
| --- | --- | --- | --- | --- | --- |
| Every job of a run, no step started | 234 jobs in 46 runs | `The job was not started because recent account payments have failed or your spending limit needs to be increased` | 2026-07-11 / 2026-12-11 | Actions billing | Outside the repository; a re-run after it is resolved passes |
| `Brakeman + bundle-audit`: dependency scan | 47 runs on 13 branches | advisory published for a gem already in `Gemfile.lock` | 2026-06-21 / 2026-12-11 | The advisory database changes under every open pull request | Real finding, wrong place: it blocks unrelated pull requests until the gem is updated on main |
| `ruby/setup-ruby` | 24 jobs in 8 runs | `Unavailable version 3.3.2 for ruby on ubuntu-26.04` | 2026-12-11 | `ubuntu-latest` moved to an image with no build of the pinned Ruby | Fixed on main (Ruby 3.3.14) |
| Production smoke tests | 602 of 603 scheduled runs | `Smoke suite requires SMOKE_BASE_URL, SMOKE_TEST_EMAIL, ...` | 2026-06-24 / 2026-12-10 | The workflow's secrets were never set | A standing failure, not a flake |
| `Storage (Azurite)`: install ImageMagick | 2 on 2 branches | apt: `packages.microsoft.com ... 403 Forbidden` | 2026-12-11 / 2026-12-12 | `apt-get update` refreshed every package source on the runner image, including third-party ones the job never uses; one of them answering 403 failed the step | Fixed: the job keeps only Ubuntu's own sources before updating |
| `Queue in Puma`: set up job | 1 | `Failed to download action ... codeload.github.com ... timed out` | 2026-12-11 | GitHub | Outside the repository |
| iOS: Swift unit tests, no step | 1 | `The job was not acquired by Runner of type hosted` | 2026-12-11 | No macOS runner assigned | Outside the repository |

Also in the history and not flaky: failures that were the change's own (RuboCop, Brakeman, the app map and route sweeps after a merge from main, `Queue in Puma` and `Storage` on two branches that broke them, one `Rollback safety` finding, one shellcheck finding).
