---
id: S2F-170
title: A browser that sends Do Not Track or Global Privacy Control loads no Google Analytics or Plausible
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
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
4. A cached copy made for a browser without the signal is never used for one with it, or the reverse. Every page sent with `cache_public` or `cache_listing` names `DNT` and `Sec-GPC` in `Vary` and keeps the values Rails adds. A request with the signal that offers the no-signal `ETag` gets a full 200, not a 304, and the reverse; the same signal still gets a 304. `Cache-Control` values do not change.
   Verify: integration: `spec/requests/public_pages_http_cache_spec.rb` "names the privacy signals in Vary" (`/faq` and `/fishing-spots`), "gives a browser with the signal its own validator" (`/fishing-spots`, both directions), "still answers 304 to the same signal"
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/427 (head `9477c2f4`, base `7d1dca60`)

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
