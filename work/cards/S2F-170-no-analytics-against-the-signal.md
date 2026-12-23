---
id: S2F-170
title: A browser that sends Do Not Track or Global Privacy Control loads no Google Analytics or Plausible
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-170-no-analytics-against-the-signal
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []           # Scott decided the behaviour on 2026-12-22 (16:47Z)
overlaps: [S2F-160, S2F-162, S2F-167]   # layouts/_turbo_meta; nothing shared with S2F-168 but docs/app_map.yml
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test]
attempts: { review: 0, qa: 1, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 427
---

## Why
On 2026-12-22 (16:47Z) Scott decided to keep Google Analytics but respect the signal. The policy
sentence approved with it (S2F-165) says: "We do not load it when your browser sends a Do Not Track
or Global Privacy Control signal." Today that is untrue: `layouts/_analytics` never checks. The
refiner requested the live `/faq` with `DNT: 1` and `Sec-GPC: 1`, and it still loaded `gtag.js`. That page is also
sent as `public, max-age=21600` with nothing in `Vary` about the signal, so a check in the layout
alone could let a cache hand one visitor's copy to another.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. A page requested with `DNT: 1` or with `Sec-GPC: 1` contains no Google Analytics: no `googletagmanager.com` script and no inline `gtag` code. This holds on the landing page, a public page, the public 404 page, sign-in and a signed-in page.
   Verify: e2e: `e2e/pages.spec.ts` "a browser that asks not to be tracked requests no analytics" (one run per header; proves it on the live site in the post-deploy gate, since CI renders no tag) · integration: `spec/requests/analytics_signal_spec.rb` "loads no Google Analytics with DNT: 1", and the same for `Sec-GPC` · unit: `spec/controllers/concerns/privacy_signal_spec.rb` "is true for DNT: 1", "is true for Sec-GPC: 1"
2. The same holds for Plausible when it is the configured tool.
   Verify: integration: `spec/requests/analytics_signal_spec.rb` "loads no Plausible with DNT: 1", and the same for `Sec-GPC`
3. With no signal, or with `DNT: 0` and `Sec-GPC: 0`, the configured tag loads as it does today.
   Verify: integration: `spec/requests/font_loading_spec.rb` "loads Google Analytics async", "loads Plausible deferred" (existing, unchanged); `spec/requests/analytics_signal_spec.rb` "loads analytics when the headers are present but off" · unit: `spec/controllers/concerns/privacy_signal_spec.rb` "is false without the headers, and for 0"
4. A cached copy made for a browser without the signal is never used for one with it, or the reverse, by address or by Back when the browser takes the page from its cache. Every page that can render analytics, publicly cached or not, names `DNT` and `Sec-GPC` in `Vary` and keeps the values Rails adds; so do a refused form shown again and a 304. A request with the signal that offers the no-signal `ETag` gets a full 200, not a 304, and the reverse; the same signal still gets a 304. `Cache-Control` values do not change.
   Verify: integration: `spec/requests/analytics_signal_spec.rb` "names both headers in Vary on every page that can render analytics" (at least the landing page, sign-in, terms, the public 404 and `/catches`), "names them when a refused form is shown again", "names them on a 304 of a page that is not publicly cached"; `spec/requests/public_pages_http_cache_spec.rb` "names the privacy signals in Vary" (`/faq` and `/fishing-spots`), "gives a browser with the signal its own validator" (`/fishing-spots`, both directions), "still answers 304 to the same signal"
5. When the signal is switched on in an open tab, the next in-app link is a full page load, so an analytics script loaded earlier is gone. Links after that are ordinary Turbo visits again, on every layout.
   Verify: e2e: `e2e/pages.spec.ts` "switching the privacy signal on reloads the next page once" · integration: `spec/requests/turbo_track_spec.rb` "tracks the privacy signal the same way on every layout" (with each header; none without)
6. Blog views are still not counted for a browser that sends either signal.
   Verify: integration: `spec/requests/blog_spec.rb` (existing example that posts a view with `DNT: 1` and `Sec-GPC: 1`, unchanged)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Check the request headers on the server, not `navigator.doNotTrack` in the browser. The policy speaks of what the browser sends, and the blog and the signup word already use the headers.
- One shared predicate: new concern `app/controllers/concerns/privacy_signal.rb`, private `privacy_signal?`, true when `DNT` or `Sec-GPC` equals `'1'`. Include it in `ApplicationController` and expose it with `helper_method`.
- `BlogController#countable_view?` uses it. Do not edit `SignupRef` or its spec: PR 425 (S2F-168) is rewriting the same lines. Pointing its `signup_ref_refused?` at `privacy_signal?` is a later clean-up.
- `layouts/_analytics` gets one more condition, `!privacy_signal?`, around both tools. Plausible follows the same rule although it sets no cookies: the policy says we do not track when the signal is on, and switching tools must not undo that.
- `BasePublicController`: add `DNT` and `Sec-GPC` to `Vary` in both `cache_public` and `cache_listing`, through one small helper that appends and never replaces. Add `privacy_signal?` to the class-level `etag` block. Both are needed: `Vary` separates stored copies, the `ETag` stops a 304 from keeping the wrong one. Do not make these pages private or shorten their lifetimes.
- Turbo keeps a script once it has loaded. In `layouts/_turbo_meta`, when `privacy_signal?`, render `<meta name="privacy-signal" content="on" data-turbo-track="reload">`, just above the `turbo-prefetch` tag (the open PRs add lines below it). Every layout renders this partial, so the tag differs only when the signal itself changes.
- Do not put `data-turbo-track` on the analytics script, and do not use `turbo-visit-control`. Admin and the unsubscribe pages have no analytics, so the first would reload every move to and from them and lose the redirect's notice (S2F-136). The second would reload every page for these visitors. The single reload when the signal changes may lose one notice; that is accepted.
- No flag: nothing changes on screen, and a flag that starts off would leave the approved policy sentence untrue. No edit to `docs/feature_flags.yml`.
- No migration. No change to the content security policy: it allows hosts and loads nothing, and visitors without the signal still need them.
- Judge: this stays one PR. Criteria 1 to 3 are one condition in one partial; criterion 4 has to ship with it, or a stored copy undoes it; criterion 5 is one meta tag from the same predicate; criterion 6 only guards the blog's switch to it. Six criteria is the limit: anything found on the way becomes an idea, not a seventh.
- Judge: if criterion 5 turns out to need more than that one tag, or to reload more than once per change of the signal, stop and send it back. It is the one part that can be split off, because the next full page load removes the script anyway.
- Judge: `flag: none` is an accepted exception to the flag guardrail: nothing changes on screen, and a flag that starts off would keep loading analytics against the signal.
- Judge: S2F-165 goes live at least 6 hours after this card's release, not together with it (this replaces "or together with it" in the release-order note). `cache_public` lets a browser reuse a page stored before the release for up to 6 hours, with the script in it, so until then the policy sentence is not yet true for everyone.
- Judge (2026-12-22, after QA round 1): criterion 4 is widened, not split off. Its first sentence already promised this, and the gap came from the card's own design, which named only the publicly cached pages. `PrivacySignal` sets `Vary` in one `before_action` for every `ApplicationController` response, appending and never replacing. This replaces the "`Vary` in both `cache_public` and `cache_listing`" part of the `BasePublicController` line above; its `ETag` part stands. `Cache-Control` stays as it is: no `no-store`, no shorter lifetimes. It is still one PR and six criteria.
- Judge: QA repeats its Back check by hand in a real browser on the new head, because Playwright's request guard turns the browser cache off and no committed test can show it.
- Judge: accepted limits. Back to a page the browser still holds in memory brings back the script already running there, until the next link (criterion 5). A page that was not publicly cached and was stored before the release has no `DNT` in `Vary`, so Back may reuse it even after the 6 hours; nothing in the code can recall it. The 6-hour wait for S2F-165 stays as it is.

## Out of scope
- The policy text (S2F-165).
- `SignupRef` and Sentry (S2F-168).
- Deleting `_ga` cookies set on earlier visits without the signal. They stay in the browser, but no script reads them on our pages.
- Google Maps, YouTube and Turnstile, which are not analytics.
- A consent banner, or any Google Analytics property setting.

## Notes for the developer
- Files: the new concern, `application_controller.rb`, `base_public_controller.rb`, `blog_controller.rb`, `layouts/_analytics.html.erb`, `layouts/_turbo_meta.html.erb`, the spec files above, `docs/app_map.yml` (add the concern and both new specs; add the rule to the public-pages notes).
- Checked on `origin/main` at `7d1dca60`:
  - Only `application`, `home` and `public` (web) render analytics, all through `layouts/_meta`. The admin layout and both `+app` layouts do not.
  - Only `BasePublicController` sends cacheable pages. All others get Rails' default (private, revalidate), and their `ETag` comes from the body. The one view fragment cache (`public_spots/index`) is inside the page body, not the head.
  - The live response came through Heroku's router with no sign of a CDN. Browsers and proxies can still store these pages.
  - Rails appends `Accept, X-Requested-With` to an existing `Vary`, so setting ours before the render is safe.
- Analytics renders only in production: stub `Rails.env.production?` and the ids as `font_loading_spec.rb` does. HTTP caching is off in tests: switch it on as `public_pages_http_cache_spec.rb` does.
- `e2e/pages.spec.ts` also runs against production, so its tests stay read-only. For criterion 1, record requests to `googletagmanager.com`, `google-analytics.com` and `plausible.io` and expect none. For criterion 5, set a marker on `window`, set the header with `page.setExtraHTTPHeaders`, click a link (marker gone), set it again and click another (marker kept).
- PRs 408, 412 and 415 edit `_turbo_meta`; PR 416 edits other lines of `blog_controller.rb`. Whichever merges second keeps both changes.
- Release order: before PR 418 (S2F-165) or together with it, never after. If this release is rolled back once the policy is live, the policy sentence must come out too.
- Copies stored before the release have no `DNT` in `Vary`. A browser may reuse one, with the script in it, for up to 6 hours (`/faq`, `/fish`). Nothing in the code can recall them.
- Expect Google Analytics to count fewer visits after the release. That is the intended effect, not a fault.
- Invariants: spot privacy and feed order are untouched, no query is added (N+1), and never log the headers.

## Log
- 2026-12-22 refiner: created from Scott's decision at 16:47Z; the live `/faq` and `origin/main` at `7d1dca60` checked, no spec run
- 2026-12-22 judge: approve (gate 1 round 1): 6 observable criteria with Verify paths, one PR, no migration, no hard stop. Read in the code: the analytics partial never checks the signal, only `BasePublicController` pages are publicly cacheable, Rails 8.1.4.1 appends to an existing `Vary`, and Turbo reloads when the tracked tags differ. Four design lines added; the main one is that S2F-165 follows at least 6 hours later. No tests run by the judge
- 2026-12-22 developer: PR 427 opened at head `9477c2f4`; quick checks and the relevant e2e pass, `CI gate` not waited for
- 2026-12-22 reviewer: approve (round 1) at head `9477c2f4`, 0 findings; 7 mutations caught, cached copies and the Turbo reload checked in a browser; `CI gate` still queued, so not yet a merge signal
- 2026-12-22 qa: fail (round 1) on `9477c2f4`: criteria 1, 2, 3, 5 and 6 pass; 4 fails on pages outside `cache_public`/`cache_listing`: with the signal switched on, Back reuses the stored copy and loads analytics (no `DNT`/`Sec-GPC` in `Vary`). No tests added
- 2026-12-22 developer: QA's finding on criterion 4 fixed and `origin/main` `5fca45fa` merged, local head `6c89dc07`, **not pushed** (coordinator's hold, macOS runners); quick checks, e2e and the Back check pass
- 2026-12-22 judge: criterion 4 widened after QA round 1 to every page that can render analytics, not split off; three design lines added. Without it the approved policy sentence is untrue after a press of Back, and the fix is one shared `before_action` in place of two calls. The new head needs a review of that change, QA on criterion 4 and a green `CI gate`
- 2026-12-22 reviewer: approve (round 2) at local head `6c89dc07`, 0 findings; `Vary` on every response, Back checked in Chromium on 12 pages with each header, caching and 304s as on `main`; round 1 had missed the Back case. `CI gate` pending: the head is not pushed
- 2026-12-22 qa: pass (round 2) on `6c89dc07`: the Back failure is gone on all 7 pages and 4 more, for each signal and both tools; criteria 1 to 3, 5 and 6 and public page caching unchanged; `CI gate` green; no tests added
- 2026-12-22 risk-scorer: `6c89dc07` against main `5fca45fa`: auto_merge/medium (32 points), changed lines 14/14, 0 gaps, `CI gate` success; updated the `Vary` line of the PR 427 body
- 2026-12-22 releaser: **not merged**. PR 427 head `6c89dc07` is one records-only merge behind `main` (`d7f2b7eb`, PR 428), so the up-to-date check fails; a clean catch-up (workflow step 7) is needed. Every other check passed at 20:11Z (`CI gate` success, no hard stops, slot free with `--cap 99`). Rollback target if merged before anything else deploys: Heroku v274, commit `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`. For the release: S2F-165 (PR 418) not live before 6 hours after it; if it is rolled back once 418 is live, the policy sentence comes out too
- 2026-12-22 conflict-resolver: main `d7f2b7eb` (PR 428, `work/` only) merged as `2d7a3a66` and pushed; catch-up clean; app map check and the card's specs pass
- 2026-12-22 reviewer: `Diff identity: same` on `2d7a3a66` (was `6c89dc07`) after the clean catch-up with main `d7f2b7eb`; approve stands; `CI gate` must be green on this head
- 2026-12-22 risk-scorer: `2d7a3a66` against main `d7f2b7eb`: auto_merge/medium, changed lines 14/14, 0 gaps; `CI gate` still running at 20:16Z (no failures), must be green before merge
- 2026-12-22 releaser: merged PR 427 (squash, head `2d7a3a66`) as `6410a451` at 20:48:14Z; rollback target Heroku v274, `d7f2b7eb`. Re-checked: `CI gate` success, QA pass, Risk auto_merge, hard stops none, PR clean and up to date, slot free (`--cap 99`). No `## Visual` or `## Privacy` section: neither check ran. S2F-165 (PR 418) not live before 2026-12-23 02:48Z at the earliest
- 2026-12-22 release-watcher: **not released**. Heroku held `6410a451`: `CI gate` on `main` failed at 21:20Z only because iOS UI got no macOS runner (both attempts). Production stays on v274 (`d7f2b7eb`), nothing rolled back, no code defect found. Fix idea I-130; needs Scott to re-run iOS UI and then `CI gate`
- 2026-12-23 release-watcher: **released** as v277 (2026-12-22T23:55:21Z, merge S2F-174 (PR 434, `27ad1470`)); post-deploy gate 72 of 72 and health checks passed (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51202687671), Sentry healthy for 30 minutes, live signal checks pass. PR 418 not before 2026-12-23T05:55:21Z

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/427 (pushed head `9477c2f4`)
Local head `6c89dc07`, with `origin/main` `5fca45fa` merged. **Not pushed**: held by the coordinator until PR 408 has its macOS runner. The PR body still describes `9477c2f4`; its `Vary` line needs an update with the push.

Answer to QA round 1:
1. Back reuses a stored copy (criterion 4): fixed. `PrivacySignal` now sets `Vary` in a `before_action`, so every response of `ApplicationController` names `DNT` and `Sec-GPC`; the two calls in `BasePublicController` are gone, so there is one place. It runs before the action, so the public 404, forms shown again after a refusal, and 304s carry it. It appends to a `Vary` already there, and Rails still adds its own names. The prepended Devise callbacks that run earlier only redirect. The static `public/*.html` error pages have no analytics. `Cache-Control`, the `ETag` rule and the 304 specs are unchanged.
   - Specs, red in `994e31f6` before the fix: `analytics_signal_spec.rb` "names both headers in Vary on every page that can render analytics" (`the landing page with {}: Vary is ["Accept", "X-Requested-With"]`), "names them when a refused form is shown again" and "names them on a 304 of a page that is not publicly cached" (each `expected ["Accept", "X-Requested-With"] to include "DNT" and "Sec-GPC"`); `privacy_signal_spec.rb` "names both headers in Vary, after any the response already has".
   - Browser check (Chromium, tag rendered with a made-up id, not committed): load, leave by a full load, switch the signal, Back. Ten pages: `/`, sign-in, terms, the public 404, `/faq`, `/fishing-spots`, `/blog`, `/catches`, `/trips`, `/feed`, each header. Before: 14 of 20 failed, the seven pages QA named. After: 0 of 20. Switching the signal off is right too, and with no change Back still uses the stored copy (0 bytes). Not committed as an e2e test: it needs the browser's cache, which Playwright turns off once `e2e/guard.ts` routes requests.
   - The text of criterion 4 still names only `cache_public` and `cache_listing`; changing it is the judge's call. The design line that puts `Vary` in `BasePublicController` is superseded by this fix.

Checks on `6c89dc07`, 2026-12-22, all passing: `bin/verify --fast` (2674 examples, 0 failures, 63 pending; Vitest 101 passed), `bin/lint`, brakeman (0 warnings), `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (14/14 lines, 4/4 branch arms), `yarn budget`, `bin/e2e e2e/pages.spec.ts e2e/turbo.spec.ts` (46 passed), and six spec files under the four `SPEC_CLOCK` values. `bin/risk-score`: auto_merge, tier medium, 32 points. `CI gate` has not run on this head.

Round 1, on `9477c2f4`:

Checks on 2026-12-22, all passing: `bin/verify --fast` (2665 examples, 0 failures, 63 pending; Vitest 101 passed), `bin/lint`, brakeman (0 warnings), `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (14/14 lines, 4/4 branch arms), `yarn budget`, and the five new or extended spec files under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day.
`CI gate`: not waited for at hand-off. The full suite was not run. `gitleaks` is not installed here, so no local secret scan.

Red first (before any app code):
- `bin/rspec spec/controllers/concerns/privacy_signal_spec.rb`: `uninitialized constant PrivacySignal`
- `bin/rspec spec/requests/analytics_signal_spec.rb`, "loads no Google Analytics with DNT: 1", and Sec-GPC: `the landing page loads Google Analytics`
- same file, "loads no Plausible with DNT: 1", and Sec-GPC: `the landing page loads Plausible`
- `bin/rspec spec/requests/public_pages_http_cache_spec.rb`, "names the privacy signals in Vary": `/faq with {}: Vary is ["Accept", "X-Requested-With"]`
- same file, "names them on a 304 as well": `expected [] to include "DNT" and "Sec-GPC"`
- same file, "gives a browser with the signal its own validator", each header: `expected: value != "W/..."`, got the same ETag
- `bin/rspec spec/requests/turbo_track_spec.rb`, "tracks the privacy signal the same way on every layout": `/ with {"DNT" => "1"} {}: []`
- `bin/e2e e2e/pages.spec.ts`, "a browser that asks not to be tracked requests no analytics" (4 runs): `locator('meta[name="privacy-signal"]')`, `element(s) not found`
- same file, "switching the privacy signal on reloads the next page once": `Expected: 0, Received: 1` (the marker survived the link)
- Green from the start, as guards: the two "headers are present but off" examples, "still answers 304 to the same signal", and the existing blog and font examples.
- Written after the code: `spec/controllers/base_public_controller_spec.rb`, for a branch arm `bin/changed-lines-coverage` found untested. Its first example fails with the signal taken out of the `etag` block. `each_page` in `analytics_signal_spec.rb` was also tidied after green; its 4 signal examples fail against the old partial.

e2e: `bin/e2e e2e/pages.spec.ts e2e/turbo.spec.ts`, 44 passed. It ran on `e64db9c6`; the later commit changes only specs and the app map.
Criterion 1's browser test sees no analytics tag in CI. To check that it can fail, the tag was temporarily rendered outside production with a made-up id (not committed): it passed with the signal check, and all 4 runs failed without it.

Files: new `app/controllers/concerns/privacy_signal.rb`; `application_controller.rb`, `base_public_controller.rb`, `blog_controller.rb`, `layouts/_analytics.html.erb`, `layouts/_turbo_meta.html.erb`, `docs/app_map.yml`, `e2e/pages.spec.ts`; new `privacy_signal_spec.rb`, `analytics_signal_spec.rb` and `base_public_controller_spec.rb`; `public_pages_http_cache_spec.rb`, `turbo_track_spec.rb`.

For the reviewer:
- Nothing beyond the card's criteria. Criterion 5 needed only the one tag, and it reloads once per change of the signal.
- `bin/risk-score`, run before the last commit: more_tests, tier medium, 32 points. Its one gap asks for `spec/requests/base_public_spec.rb`; the request-level cover is in `public_pages_http_cache_spec.rb`.
- Overlap: PRs 408, 412 and 415 edit `_turbo_meta`, 416 edits `blog_controller.rb`, 422 edits `application_controller.rb`, and 408, 413 and 416 edit `e2e/pages.spec.ts`. Trial merges had no conflict in this PR's files, except `docs/app_map.yml` with 422 and 334, which both conflict with `main` already.
- `SignupRef` is untouched (PR 425).
- Release at least 6 hours before PR 418.

## Review
Diff identity: same (2026-12-22, clean catch-up with main `d7f2b7eb`, PR 428). The round 2 verdict below stands: approve.
Old base `5fca45fa99854271efbf3f36592885b9bf35b838`, old head `6c89dc0764d496bb3af694b2c04fb1781dce2018`, new main `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`, new head `2d7a3a6683194c2109ccbafc2eb13b5a3367e4e8`. `bin/catch-up-check` exits 0. The new head's tree equals an automatic merge of the old head and main, and only files under `work/` differ from the old head. No tests were run again.
`CI gate`: must be green on `2d7a3a66` before merge; it was still running at hand-off of this check.

Verdict: approve (round 2). Local head `6c89dc0764d496bb3af694b2c04fb1781dce2018`, base `5fca45fa`, PR 427. No blocking findings.
`CI gate`: **pending**. This head is not pushed, so no check has run on it. The card must not merge until `CI gate` is green on the pushed sha, and that sha must be this one.
Earlier: round 1 approved `9477c2f4` with 0 findings. That round missed QA's Back finding: it tested stored copies by address on public pages only, and took "private, revalidate" to be enough for the rest.

Findings: none.

What changed since `9477c2f4`: a clean merge of `origin/main` (the same tree as an automatic merge), red specs in `994e31f6`, then the fix in `6c89dc07`. The fix moves `Vary` from two calls in `BasePublicController` to one `before_action` in `app/controllers/concerns/privacy_signal.rb:13`.

- **Controllers outside `ApplicationController`:** only `ReadinessController`, `RevisionsController` and `SmokeSignupsController` (and Rails' own `/up`). None renders a layout with analytics.
- **Callback order:** the new callback is declared before `authenticate_user!` and `ensure_eula!`, so their halts come after it. The callbacks that run earlier (Devise's and Turnstile's prepended ones, the CSRF check) end in redirects, which carry no page. A refused sign-in or sign-up shown again does name both headers.
- **Turbo Stream, JSON and XML:** the feed's paged stream, the map data and the sitemap gain only the two names in `Vary`. No controller streams with `ActionController::Live`.
- **Caching and 304s:** 27 requests, each repeated with its `ETag`, compared with `origin/main`. Status, type, `Cache-Control` and 304 answers are the same, and `Vary` differs only by the two names. The one other difference, a 200 or a 304 on `/`, happens on `main` too: the sign-up form's hidden anti-spam field changes at random.
- **Back, in Chromium with HTTP caching on** and the tag rendered under a made-up id: 12 pages, each header. Switched on, Back fetches the page again and requests no analytics, 24 of 24. Switched off, analytics returns, 24 of 24. Unchanged, Back still uses the stored copy (0 bytes). With the `before_action` removed all 24 fail. Pages: `/`, sign-in, sign-up, terms, the public 404, `/faq`, `/fishing-spots`, `/blog`, `/catches`, `/trips`, `/feed`, `/spots`.
- **Specs:** 297 examples, 0 failures. RuboCop and the app map check are clean. The five committed privacy-signal browser tests pass.
- **Mutations, each caught:** `before_action` removed; `Vary` replaced instead of appended; run after the action instead of before; signal out of the `etag` block.

Accepted limits, as the judge wrote them: a page still held in the browser's memory comes back with its script running until the next link; a private page stored before the release may be reused by Back even after the 6 hours. Safari and Firefox were not tested.

Before merge: the PR body still describes `Vary` as set on publicly cached pages only; update it with the push.

Optional:
- `spec/requests/turbo_track_spec.rb:66` compares the tag across layouts, but no committed test follows a redirect's notice with the signal on (checked by hand in round 1).

Review-only principles: 1 n/a, 2 n/a, 3 ok (one `Rails/RenderInline` disable in a spec, reason true), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 n/a (nothing visible changes), 12 ok

## QA
Verdict: pass (round 2, 2026-12-22, head `6c89dc0764d496bb3af694b2c04fb1781dce2018`, `main` `5fca45fa` merged in). No findings.

History: round 1, fail on `9477c2f4`: with the signal switched on, Back reused the stored copy of `/`, sign-in, terms, the public 404, `/catches`, `/trips` and `/feed`, and loaded analytics. Fixed in this head.

| # | Result | Evidence |
| --- | --- | --- |
| 1 | pass | `analytics_signal_spec` "loads no Google Analytics with DNT: 1" and Sec-GPC; the four `pages.spec.ts` runs. By hand: no analytics in the page and no request, 11 pages, each signal |
| 2 | pass | `analytics_signal_spec` "loads no Plausible with DNT: 1" and Sec-GPC. By hand: the same 11 pages, each signal |
| 3 | pass | `font_loading_spec`; `analytics_signal_spec` "headers are present but off". By hand: both tools load without a signal, and again after it is switched off; Google Analytics also with `DNT: 0` |
| 4 (reworded) | pass | The three new `analytics_signal_spec` examples; `public_pages_http_cache_spec`. By hand: below |
| 5 | pass | `pages.spec.ts` "switching the privacy signal on reloads the next page once"; `turbo_track_spec`. By hand: one full load at the first link, on and off; the second link with the signal on is a Turbo visit |
| 6 | pass | `blog_spec`; not repeated by hand |

**Back, by hand** (Chromium with its cache on, made-up ids, a local stand-in for the analytics hosts; each page left by a full load)
- Pages: the seven that failed, and `/faq`, `/fishing-spots`, `/blog`, sign-up. Each with Chromium's own Do Not Track setting and with a `Sec-GPC` header, for Google Analytics and for Plausible.
- Signal switched on: 44 of 44 fetched the page again and made no analytics request.
- Switched off: 44 of 44 fetched it again and analytics loaded.
- Unchanged, signal off: 44 of 44 still used the stored copy (0 bytes), so Back is as fast as before.

**Public page caching** (10 addresses, four header sets)
- `Cache-Control` is as in round 1 where I had recorded it: `/faq` 6 hours, `/fishing-spots` 5 minutes, `/blog` 1 hour, the others private. `/fish` is 6 hours.
- `/fishing-spots`: 304 for the same signal, a full 200 for the other, both ways. `/faq` with the signal off comes from the browser's cache on Back.
- `/sitemap.xml` names the two headers as well. It has no analytics, so only its `Vary` changes.

**What I ran**
- The card's seven spec files: 153 examples, 0 failures, plain and with `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end`, `leap-day`.
- The five named browser tests, and the blog sort test that came with `main`: passed. `bin/verify --fast`: passed (2,674 examples, 0 failures, 63 pending; 101 JS tests). `bin/spec-for` not run: the spec files were run by name.
- `bin/risk-score`: auto_merge, 14/14 changed lines, no gaps.
- `CI gate` on this head: success, the mutation checks included.
- No tests added; the head is unchanged. Script and logs: `/tmp/qa170-evidence/` (`back2.mjs`).

**Not tested**: Safari, Firefox, a browser that sends Sec-GPC by itself (the header was added by the test tool), the real Google script, a restart with restored tabs. The judge's accepted limits (a page still held in memory; copies stored before the release) were not tested again.

## Risk
Round 2, 2026-12-22, head `2d7a3a6683194c2109ccbafc2eb13b5a3367e4e8`, base `origin/main` `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`.
History: round 1 (`6c89dc07`, base `5fca45fa`): auto_merge/medium, 14/14, `CI gate` success.

Verdict: auto_merge (on the score; not to be merged until `CI gate` is green on this head)

- Tier medium, 32 structural points: auth 20 (`app/controllers/application_controller.rb`, `app/controllers/concerns/privacy_signal.rb`), size 12 (423 lines, 13 files).
- Changed-line coverage 100% (14/14), tier needs 90%. Branch arms 4/4.
- Gaps: none. Hard stops: none. No raise: the diff was read, and the only analytics tags in `app/` are in `layouts/_analytics`.
- CI on the head, read 2026-12-22 20:16Z: `CI gate` **still running**, not green. No check has failed; RSpec (system and non-system), Playwright, XCUITest and the four mutation shards have not finished. A failed gate makes this `red`.
- Local run: a subset (the card's seven spec files): 153 examples, 0 failures. The whole suite is left to CI.

Not gaps, for the releaser:
- Catch-up with `d7f2b7eb` (`work/` files only): the added and removed lines against main are the same as in round 1.
- Release order: at least 6 hours before PR 418 (S2F-165).

## Conflicts
Verdict: resolved (2026-12-22, main `d7f2b7eb` merged into the branch as `2d7a3a66`)

History: first catch-up recorded here; the developer merged main `5fca45fa` earlier (`## Dev`).

No conflict and no hand edits. Main brought in only PR 428, records under `work/`; no file of this card changed on both sides.

Quick checks on `2d7a3a66`, after the push: `bin/app-map --check` pass; the card's specs (privacy signal, analytics, HTTP cache, Turbo tracking, font loading, base public controller, blog): 153 examples, 0 failures. `bin/verify --fast`, `bin/lint` and `bin/e2e` were not run again, since only `work/` files came in. `CI gate` on this head not read.

Catch-up: clean
Old base `5fca45fa99854271efbf3f36592885b9bf35b838`, old head `6c89dc0764d496bb3af694b2c04fb1781dce2018`, new main `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`, new head `2d7a3a6683194c2109ccbafc2eb13b5a3367e4e8` (`bin/catch-up-check`, exit 0, no reasons).

## Release
- 2026-12-22 merged: PR 427, squash `6410a45136fefe575df89ca0803b29acdd0b323e`, 20:48:14Z (head `2d7a3a6683194c2109ccbafc2eb13b5a3367e4e8`).
- Live before the merge (rollback target): Heroku v274, commit `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`.
- S2F-165 (PR 418) must not go live before 6 hours after this release is live (not before 2026-12-23 02:48Z; count from the Heroku release time, which is later than the merge).
- If this release is rolled back after PR 418 is live, the policy sentence about Do Not Track and Global Privacy Control must come out too.
- Release: **failed, never deployed** (release-watcher, 2026-12-22). There is no Heroku release time, so the 6-hour clock for PR 418 has **not started**; "not before 02:48Z" above no longer holds.
  - Heroku: no release of `6410a451` by 21:23Z (35 minutes from merge); at 21:24Z still v274, commit `d7f2b7eb`. No new release version.
  - `CI gate` on `main`: failure, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51166087330. The one failed job is `XCUITest (app + dev server)` (iOS UI, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51166087040): cancelled on attempt 2, "not acquired by Runner of type hosted". iOS UI had passed on the PR head `2d7a3a66`.
  - Post-deploy gate: not run (none was started by hand). Sentry watch: not run (nothing new was live).
  - Live-site signal checks: **not done**. This session's network policy refuses `spot2fish.com` (HTTP 403 from the proxy), and the release is not live anyway.
  - Undone: nothing; production never ran the change.
  - `main` holds code production does not run: release freeze (workflow rule 8). A later merge that does not trigger iOS UI could pass `CI gate` and deploy this change with it.
  - Fix idea: I-130 (release attempt 1).
  - Status: needs_scott.
- 2026-12-22 v275 (`87f9f6b2`, with PR 417) went live at 22:26:49Z, failed the post-deploy gate on one browser test (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51186337065) and was rolled back as v276 at 22:30:20Z. This supersedes "never deployed" above.
- **Released** with S2F-174 (release-watcher, 2026-12-23). The entries above about the failure, the freeze and needs_scott are history.
  - Heroku: v277, commit `27ad14706293970f24788fd3f1f220c846f847e7`, created **2026-12-22T23:55:21Z**. Previous and rollback target: v276, code `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`. It carries S2F-174 (PR 434), S2F-170 (PR 427) and PR 417.
  - Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51202687671 (curl checks 26 of 26; Playwright 72 passed, including "switching the privacy signal on reloads the next page once" and the no-analytics tests).
  - Sentry watch: healthy from release to 00:27:35Z, no regression reasons. Foreground windows with the same `--since`: 9 min (6 checks, ended 00:06:12Z), 8 min (5, 00:14:36Z), 9 min (6, 00:24:47Z), 2 min (2, 00:27:35Z). `monitor.yml` did not run inside the watch. `/up/ready` ok at the end.
  - Live, read-only, `https://www.spot2fish.com` (at 23:55Z and 00:27Z): `/`, `/faq`, `/users/sign_in`, `/privacy-policy` each load Google's script with no signal and not with `DNT: 1` or `Sec-GPC: 1`; `Vary` names `DNT` and `Sec-GPC` on all 12 responses.
  - Undone: nothing.
  - S2F-165 (PR 418): not before **2026-12-23T05:55:21Z**.
  - Status: released.
