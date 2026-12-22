---
id: S2F-160
title: A shared catch link opens a no-login page for that catch, and stops working the moment the catch should be hidden
status: in_checks        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-160-public-catch-share-page
depends_on: [S2F-150, S2F-163]   # S2F-150 (PR 386) adds app/helpers/catches_helper.rb, named in the flag entry; S2F-163 adds remember_signup_ref
touches_schema: false
ios: false
flag: catch_share_link
hard_stop: [gate_integrity, product]   # gate_integrity: new class: privacy entry in docs/feature_flags.yml; product: open question 1 (under-18s, missing birthdates)
overlaps: [S2F-150, S2F-161, S2F-162]   # S2F-150 (PR 386) appends its own entry to docs/feature_flags.yml and edits docs/app_map.yml; config/routes.rb and rack_attack.rb are shared with S2F-161
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 2, refine: 1 }
risk: hard_stop/high
pr: 408
---

## Why
I-021 (picked by Scott 2026-12-19). `catches#show` needs a login, so a catch texted to a friend
lands on a login wall. This card adds the page behind the link, without the photo (S2F-161) or
the Share button (S2F-162). It carries the privacy rules, so nothing can hand out a link until
they are live.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Given the flag is on for the catch's angler and the catch is public, a signed-out visitor who opens `/c/<token>` gets a 200 page showing the species, length and weight when present, the date caught, the angler's display name, the place (criterion 3) and one "Log your own catches on Spot2fish" button that goes to `/?ref=catch_share`. An angler with no display name is shown as "A Spot2fish angler", never the name derived from their email. Notes, bait, weather, time of day, and catch, user and spot ids do not appear in the HTML. The preview tags follow the same rules: `og:title`/`twitter:title` like "24 in walleye, caught by Dan", `og:description` with the place and date, and the existing logo as the image until S2F-161.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch: a signed-out visitor opens the link and reaches sign-up" · integration: `spec/requests/catch_shares_spec.rb` "shows a public catch to a signed-out visitor", "never prints the email-derived name", "prints no notes, bait, weather or ids", "previews with the catch's own title and description", "the preview never names a private spot" · unit: `spec/services/catch_share_spec.rb` "names the angler by display name only"
2. The same link answers the same 404 page, checked on every request, when the catch is private from the start, was turned private after sharing, has a pending report, or was deleted; when its angler deleted their account, is suspended from posting (`posting_suspended?`), is a smoke-test account or is under 18 by their birthdate (**depends on Scott's answer to open question 1**; this is the default); when the viewer is a signed-in member who blocked the angler or whom the angler blocked; when the flag is off for the angler; and when the token is malformed, altered or signed for another purpose. The 404 never says which. Any other signed-in member sees the public page. Making the catch public again, or an admin allowing the report, makes the same link work again.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch: turning the catch private kills the link"; `e2e/pages.spec.ts` "a shared-catch link that is not valid is a 404 page" (runs against production too) · integration: `spec/requests/catch_shares_spec.rb` one example per case in "answers 404 when ...", including "answers 404 when the angler is under 18" (question 1a), plus "opens for an angler with no birthdate" (question 1b) and "works again once public or allowed"; `spec/requests/block_visibility_spec.rb` "a shared catch link is a 404 on either side of a block" · unit: `spec/services/catch_share_spec.rb` "is open only when every rule holds", "is closed to either side of a block", "is closed for an angler under 18 and opens on their 18th birthday" (question 1a), "is open for an angler with no birthdate" (question 1b)
3. The place reads "City, State" only when the catch's spot is in `Spot.publicly_listed` (the same words for anyone, the owner included). For a private, shared, reported, deleted or smoke-owned spot, or no spot, or a listed spot with no city and state, it reads "a secret spot". The spot's name, notes, address, free-text location, slug, coordinates (exact or rounded) and map never appear.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch: a private spot is only ever a secret spot" · integration: `spec/requests/catch_shares_spec.rb` "names the city and state of a listed spot", "says a secret spot for a private, shared, reported, deleted or missing spot"; `spec/routing/location_privacy_sweep_spec.rb` (new entry) · unit: `spec/services/catch_share_spec.rb` "place never falls back to address or free-text location"
4. Crawlers, caches, referrers and analytics: 200 and 404 answers carry `X-Robots-Tag: noindex, noarchive`, `Cache-Control` with `no-store` and never `public`, and `Referrer-Policy: strict-origin`. Neither the page nor its 404 loads an analytics script, even in production with analytics configured. The page is in neither the sitemap nor any public page's links, and `robots.txt` does not disallow `/c/`.
   Verify: integration: `spec/requests/catch_shares_spec.rb` "sends noindex, no-store and strict-origin on 200 and 404", "loads no analytics on the page", "loads no analytics on the 404"; `spec/requests/sitemap_spec.rb` "lists no shared catch"
5. One address asking for more than 120 `/c/` pages a minute gets a 429; a `.html` suffix, trailing slash or HEAD request does not dodge the limit.
   Verify: integration: `spec/requests/catch_share_throttle_spec.rb` "throttles the 121st request in a minute", "counts suffix, slash and HEAD variants"
6. Arriving signed out on a working share page counts as arriving from `catch_share`, so a sign-up in the same browser session is recorded even if the visitor used the header's "Get started" (unless the browser sends Do Not Track or Global Privacy Control, S2F-163). A 404 link records nothing.
   Verify: integration: `spec/requests/catch_shares_spec.rb` "a sign-up after opening the page is recorded as catch_share", "a dead link records nothing"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Route: `get 'c/:token', to: 'catch_shares#show', as: :catch_share`. `CatchSharesController < BasePublicController`; GET only.
- Token: `catch.signed_id(purpose: :catch_share)`, no expiry, no table. `Catch.find_signed(token, purpose: :catch_share)`. Name the param `token`: `filter_parameters` and `StructuredLog.scrub_path` then keep it out of the logs.
- All rules live in `app/services/catch_share.rb`: `CatchShare.find!(token, viewer:)` (raises `ActiveRecord::RecordNotFound`), `CatchShare.token_for(catch)`, `#place`, `#angler_name`. The controller adds none. Preload `:fish` and `:user`.
- Flag: `FeatureFlag.enabled?(:catch_share_link, catch.user)`, the catch's ANGLER, never `current_user`. A signed-out visitor is only "in" at `on`, so checking the viewer would make every link sent at the admins and 25% stages a 404. Off still kills every link.
- Flag class is `privacy`: it shows one member's data, on a page open to anyone. It is not `ui`. Scott approves this entry and every later stage. Append exactly one entry, after all existing ones, with no other edit to the file: `added`, `summary`, `class: privacy`, `code` (`app/controllers/catch_shares_controller.rb`, `app/services/catch_share.rb`, `app/views/catch_shares/**`, `app/controllers/catches_controller.rb`, `app/views/catches/_catch.html.erb`, `app/helpers/catches_helper.rb`), `metric: /admin Shared catch signups panel (S2F-164)`. Listing the three `catches` files now saves S2F-162 an edit to a gate file. `flag_registry_spec.rb` fails on a path that matches nothing, so PR 386, which adds the helper, must be merged first.
- Place: `Spot.publicly_listed.find_by(id: catch.spot_id)`, then its `city` and `state` columns only. Do not use `Spot#location_label`: it falls back to the free-text `location` and `address`.
- `Referrer-Policy` is `strict-origin`, not the `no-referrer` that `/unsubscribe` uses. Under `no-referrer` a Turbo visit from here to the landing page keeps the policy, and the sign-up form (`data-turbo: false`) would post `Origin: null`, which Rails refuses.
- `Cache-Control: private, no-store`; do not call `cache_public` or `cache_listing`. `noindex` only works if crawlers may fetch the page, and some preview fetchers obey `robots.txt`, so add no Disallow line.
- `content_for :skip_analytics` on the page and on its 404: the analytics tag sends the full URL, token included, and a dead link's token works again if the catch is made public again. The shared `errors/not_found` does not set it, so `CatchSharesController` overrides `render_public_not_found` to render `catch_shares/not_found`, which sets `skip_analytics` and then renders the `errors/not_found` template. Leave the shared template and `BasePublicController` as they are. `spec/requests/font_loading_spec.rb` shows how to test the analytics tag.
- No avatar on the page, although the idea lists one: avatars stay visible while unscreened and are served from permanent file URLs. Name only.
- Until S2F-161 the page shows no photo and no note about one.
- Call S2F-163's `remember_signup_ref('catch_share')` after `find!` succeeds, for signed-out visitors only.
- Rack::Attack: `throttle('catch_shares/ip', limit: 120, period: 1.minute)` on GET and HEAD paths under `/c/`, using `route_path` and `client_ip`. The limit is loose because chat apps fetch previews from shared addresses.
- Refiner's defaults for open question 1, used unless Scott answers otherwise: (a) an angler under 18 by `User#age` has no working link (404, no button), checked on every request, so links open on their 18th birthday; (b) an angler with no birthdate (`age` is nil) is allowed. If Scott answers differently, change criterion 2 and its question 1 examples to match before building.
- Judge: the `gate_integrity` stop is confirmed and covers only the one new `catch_share_link` entry (class `privacy`, outside `NewFlagEntries::LOOP_CLASSES`). Any other gate path, `config/mutation.yml` included, sends the card back.

## Out of scope
- The photo (S2F-161), the Share button (S2F-162), a "get the app" badge, comments, likes or a report form on the page.
- Opening `/c/` links in the iOS app (`WellKnownController::APP_PATHS` stays as is).
- Revoking one link while the catch stays public: turning the catch private is the off switch.

## Open questions
1. For Scott, two parts:
   a. May anglers aged 13 to 17 share a catch to a page anyone can open? Default if unanswered: no.
   b. If not, what about an account with no birthdate, whose age we cannot know? Self-service sign-up requires one, but accounts the system creates (trip invites, for example) are exempt (`User#age_gated`), and we have no count of them. Default if unanswered: they may share. The stricter choice is no link until they have a birthdate on file.

## Notes for the developer
- Files: `config/routes.rb`, `app/controllers/catch_shares_controller.rb`, `app/services/catch_share.rb`, `app/views/catch_shares/show.html.erb`, `app/views/catch_shares/not_found.html.erb`, `config/initializers/rack_attack.rb`, `docs/feature_flags.yml`, `docs/app_map.yml`, a new SCSS partial if needed.
- Sweeps that fail until the route is listed: `spec/support/route_access.rb` (PUBLIC, with the reason), `location_privacy_sweep_spec.rb`, `native_variant_sweep_spec.rb`, `ownership_sweep_spec.rb` if it picks the route up, `e2e/route_coverage.yml`.
- Invariants: spot privacy; `Spot2fish/PublicSpotScope`; `not_under_review`; blocks both ways; `ensure_eula!` is skipped by `BasePublicController` on purpose; prosopite. Feed seed/anchor and Skipper caps are not touched.
- Sentry events can carry the request path, and so the token. It grants only this page, which re-checks every rule, so that is accepted.
- Run `/privacy-audit` on the diff.
- Judge: have that audit also check the browser Back button. After a Turbo visit from `/c/` to the landing page, the analytics script is loaded there, and going Back could report the `/c/` URL. This is not confirmed; if it happens, make the visits from this page full page loads.
- PR 386 (S2F-150) merges first; add the flag entry after its `personal_bests` entry.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: revise (gate 1 round 1); needs Scott as well (gate_integrity: privacy flag entry; product: open question 1). Fixes:
  1. 8 criteria, cap 6: fold 4 (blocks) into 2 (same 404) and 6 (preview title and description) into 1 (same content rules). Keep every Verify example.
  2. The under-18 default is only a design note, so nothing tests it. Add it to criterion 2's 404 list with a request and a unit example, marked as depending on Scott's answer to question 1.
  3. Put the missing-birthdate case into question 1: the code lets an account have no birthdate (`User#age_gated` exempts system-created ones; no count available), and the card allows them without asking Scott.
  4. Criterion 5 must say the 404 page loads no analytics either. `BasePublicController#render_public_not_found` renders `errors/not_found`, which does not set `skip_analytics`, so a dead link's token would go to the analytics provider, and that token works again if the catch is made public again.
  5. Add `app/helpers/catches_helper.rb` to the flag entry's `code` list (it exists once PR 386 merges), because S2F-162 changes it and may not edit the entry.
- 2026-12-21 refiner: gate 1 fixes 1 to 5 applied. Now 6 criteria (blocks in 2, preview in 1); fix 5 also makes S2F-150 a dependency, because the flag registry spec refuses a `code` path that does not exist yet
- 2026-12-21 judge: approve (gate 1 round 2): fixes 1 to 5 all applied; 6 criteria with Verify paths. Conditional: no development until Scott answers question 1 (a and b) and approves the `catch_share_link` privacy flag entry, and PR 386 has merged. An answer other than the defaults changes criterion 2 and its examples first. Judge added one audit note

- 2026-12-21 orchestrator: Scott 20:41Z chose "Yes, adults only" (decision card): under-18s by birthdate have no working link and no button; accounts with no birthdate may share (the card said so); the privacy flag entry catch_share_link is approved, starting off. Every rollout stage still asks him.
- 2026-12-22 reviewer: approve (round 3) on `64a2f73d`: only specs changed since `42110f1d`, `CI gate` green on this head, 0 findings; `gate_integrity` stop still stands
- 2026-12-22 conflict-resolver: resolved (round 2): main `95300df5` merged as `9c3a1f43`, no textual conflicts, no hand edits; quick checks pass; catch-up not clean (`e2e/journeys.spec.ts` changed on both sides)
- 2026-12-22 reviewer: approve (round 4, code) on `9c3a1f43`: same patch as `64a2f73d`, no interaction with S2F-138 or S2F-152, 0 findings; `CI gate` still pending at 15:38Z (Playwright, iOS UI attempt 2), must be green before merge; `gate_integrity` stop still stands
- 2026-12-22 risk-scorer: `9c3a1f43` against main `95300df5`: hard_stop/high (`gate_integrity`, the `catch_share_link` flag entry only), changed lines 62/62, 0 gaps; `CI gate` still running at 15:46Z (XCUITest queued, no failures)
- 2026-12-22 conflict-resolver: resolved (round 3): main `7d1dca60` merged as `51edae23` (both sides' journeys kept), plus `882c0f22`, one spec line naming the `catch_shares/ip` throttle for main's new guard; quick checks pass; catch-up not clean
- 2026-12-22 reviewer: approve (round 5, code) on `882c0f22`: no app code changed since `9c3a1f43`, journeys conflict resolved with both sides intact, throttle assertion correct, 0 findings; `CI gate` still pending at 17:57Z (iOS UI queued, all else green), must be green before merge; `gate_integrity` stop still stands
- 2026-12-22 risk-scorer: `882c0f22` against main `7d1dca60`: hard_stop/high (`gate_integrity`, the flag entry only), changed lines 62/62, 0 gaps; `CI gate` still running at 17:59Z (XCUITest queued, no failures)
- 2026-12-22 conflict-resolver: resolved (round 4): main `5fca45fa` merged as `59c3df1c`, no textual conflicts, no hand edits; quick checks and journeys pass; catch-up not clean (`e2e/pages.spec.ts` changed on both sides)
- 2026-12-22 reviewer: approve (round 6, code) on `59c3df1c`: same patch as `882c0f22`, PR 416 does not touch the share page, 0 findings; `CI gate` still pending at 19:20Z (iOS UI attempt 2 queued, all else green), must be green before merge; `gate_integrity` stop still stands
- 2026-12-22 risk-scorer: `59c3df1c` against main `5fca45fa`: hard_stop/high (`gate_integrity`, the flag entry only), changed lines 62/62, 0 gaps; `CI gate` still running at 19:22Z (XCUITest queued, no failures)
- 2026-12-22 conflict-resolver: round 5: main `d7f2b7eb` (PR 428, `work/` only) merged as `baa0291e` and pushed; catch-up clean; app map check and the card's specs pass
- 2026-12-22 reviewer: `Diff identity: same` on `baa0291e` (was `59c3df1c`) after the clean catch-up with main `d7f2b7eb`; approve (code) stands; `CI gate` must be green on this head; `gate_integrity` stop still stands
- 2026-12-22 risk-scorer: `baa0291e` against main `d7f2b7eb`: hard_stop/high (`gate_integrity`, the flag entry only), changed lines 62/62, 0 gaps; `CI gate` still running at 20:16Z (no failures)
- 2026-12-22 releaser: **not merged** at `baa0291e`. My own `bin/risk-score` returns `gate_integrity` (the `catch_share_link` entry), `## Risk` says `hard_stop` and the card carries `hard_stop`; in `Autonomy: full` the releaser rule has no path that merges this on a recorded approval. `CI gate` success, PR clean and up to date, slot free. Also: QA ran on `42110f1d`, Visual on `64a2f73d` and Privacy on `073741f5`, before catch-ups that were not clean. Rollback target if merged before anything else deploys: Heroku v274, commit `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev

PR: https://github.com/scottmascio2115/spot2fish_v7/pull/408, head `073741f5f03a9c771f714febc487b61a6d0978c7`.

**Quick checks (2026-12-22, this worktree)**
- `bin/verify --fast`: 1 failure in 3,152 (`template_digests_spec.rb:32`, caused by the new 404 view). Fixed in `073741f5`; that spec and `catch_shares_spec.rb` then passed (40 examples). `bin/verify --fast` was not run again; CI's whole suite passed on the head.
- Passed: `bin/rubocop`, `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (62/62 lines, 16/16 arms), brakeman (0 warnings), `yarn test` (315).
- The new service, request and throttle specs, plus the sitemap and block visibility specs, passed under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end` and `leap-day`.
- `bin/e2e e2e/pages.spec.ts e2e/journeys.spec.ts -g "shared.catch"`: 9 passed on the head (Playwright's setup included; three journeys at desktop and mobile, and the 404 page). The older `logbook: a private catch` and `smart catch form` journeys passed with the form fix, before the last commit.

**CI gate**: **red on `073741f5`, and only because of iOS UI.** GitHub gave its macOS job no runner on either attempt ("The job was not acquired by Runner of type hosted"), so no iOS test ran. Every other workflow that applies is green, the full RSpec suite and Playwright included. `docs/ci.md` ("No macOS runner") says to re-run iOS UI by hand, then the gate. I tried; my GitHub access refused it (HTTP 403). To do: re-run run 51022636556, then gate run 51022636713. Gate 2 waits for that.

**Red first** (commits `9437ad95` and `558f7634`, before the code)
- `bin/rspec spec/services/catch_share_spec.rb`: `NameError: uninitialized constant CatchShare` (the file did not load, so its examples share this line)
- `bin/rspec spec/requests/catch_shares_spec.rb`: the examples that open a real link: `undefined method 'catch_share_path'`; the header, turbo-root and analytics-on-404 examples also failed, with no `/c/` route
- `bin/rspec spec/requests/catch_share_throttle_spec.rb`: `expect(response).to have_http_status(:too_many_requests)` failed in "throttles the 121st" and "counts suffix, slash and HEAD variants"
- `bin/rspec spec/requests/block_visibility_spec.rb`: `Failure/Error: get catch_share_path(CatchShare.token_for(record))`
- `bin/rspec spec/routing`: the location, native, access-list and e2e-coverage sweeps failed on `catch_shares#show`
- `bin/rspec spec/requests/catches_spec.rb -e 'box is unticked'`: `expected: ["input", "md-checkbox"] got: ["md-checkbox"]`
- `bin/e2e ... -g "shared.catch"`: journeys `NameError: uninitialized constant E2eBackdoor::CatchShare`; the 404 page `Expected: "noindex, noarchive" Received: undefined`
- Green from the start, so guards and not proof of new behaviour: `sitemap_spec` "lists no shared catch", the throttle spec's logbook example, and the turbo-root test in `turbo_runtime.test.js` (it pins Turbo itself).
- Changed after the red run: `expect_dead_link` in `catch_shares_spec.rb` first searched the 404 for telltale words and tripped on the footer's Privacy link. It now requires the page to be byte for byte the one a made-up token gets.

**A bug found on the way, fixed here, not behind the flag**
Unticking "Share this catch with your crew" on the edit form did nothing: the form sent no value for an unticked box, so the catch stayed public while the notice said "Catch was successfully updated." The journey "turning the catch private kills the link" found it. `catches/_form` now sends a hidden `0` first, as the spot form does for want_to_try. Catches anglers tried to make private before this ships are still public, and nothing records which ones.

**Files**: `app/services/catch_share.rb`, `app/controllers/catch_shares_controller.rb`, `app/views/catch_shares/`, `app/views/catches/_form.html.erb`, `app/views/layouts/_turbo_meta.html.erb`, `components/_catch-share.scss`, `config/routes.rb`, `config/initializers/rack_attack.rb`, `docs/feature_flags.yml` (one entry appended), `docs/app_map.yml`, `e2e/` (specs, route coverage, a `shared_catch` backdoor command), specs.

**For the reviewer**
1. Back button (judge's audit note): not reproduced with a real analytics script. By reading Turbo, a visit from `/c/` keeps one document, so analytics loaded on the landing page could report the `/c/` address on Back. The page and its 404 set `turbo-root` to `/c`, which makes every link from them a full page load; the journey proves that for the button.
2. A signed-in admin on either side of a block gets the 404 too. Other permalinks exempt admins; the card does not, so I took the stricter reading.
3. A listed spot with only a city or only a state shows the one it has.
4. The token is signed, not encrypted: the catch id can be decoded from the link. The id does not appear as a number in the HTML.
5. `//c/<token>` reaches the same page (Rails squeezes slashes), so this throttle counts it. The exact-path throttles (sign-in, sign-up, password reset) compare the unsqueezed path, so they look open to that dodge. I did not test or change them; it may deserve a health idea.
6. `registration_request?` in `rack_attack.rb` became a one-line method only to stay under the class length limit.
7. `/privacy-audit` was not run: I cannot start subagents. I checked the diff against the `spot-privacy` skill's rules by hand; the audit is still to do at gate 2.
8. `catch_share.rb` is not in `CRITICAL_FILES` (`spec/coverage/floor.rb`) or `config/mutation.yml`: the card rules out other gate files.

## Review
Diff identity: same (2026-12-22, clean catch-up with main `d7f2b7eb`, PR 428). The round 6 verdict below stands: approve (code). The `gate_integrity` hard stop is unchanged.
Old base `5fca45fa99854271efbf3f36592885b9bf35b838`, old head `59c3df1c2ffb951dc9c730064c96b147eae5f481`, new main `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`, new head `baa0291efe4c01474b432310e0519125043136f0`. `bin/catch-up-check` exits 0. The new head's tree equals an automatic merge of the old head and main, and only files under `work/` differ from the old head. No tests were run again.
`CI gate`: must be green on `baa0291e` before merge; it was still running at hand-off of this check.

Round 6, 2026-12-22, head `59c3df1c2ffb951dc9c730064c96b147eae5f481`, base `origin/main` `5fca45fa99854271efbf3f36592885b9bf35b838` (main's tip when read).
History: round 1 (`f5ff5f3b..073741f5`), changes: `CI gate` red, iOS UI got no macOS runner; no code problem. Round 2 (`32868fd3..42110f1d`), changes: `CI gate` red, trips journey failed on mobile; no code problem. Round 3 (`32868fd3..64a2f73d`), approve, gate green. Round 4 (`95300df5..9c3a1f43`), approve (code), gate pending when read; no interaction with S2F-138 or S2F-152. Round 5 (`7d1dca60..882c0f22`), approve (code), gate pending when read; journeys conflict resolved correctly, throttle assertion correct.

Verdict: approve (code). **`CI gate` was still pending on this head at 19:20Z; do not merge until it is `success` on `59c3df1c`.**

No blocking findings.

**The card's diff**: unchanged. `git diff 7d1dca60 882c0f22` and `git diff 5fca45fa 59c3df1c` have the same `git patch-id`; the only difference is one hunk position in `e2e/pages.spec.ts`, where main added two blog tests above the card's 404 test. The merge has no hand edits. `bin/catch-up-check` says "not clean" because both sides changed that file, so this is a review, not a `Diff identity: same` pass.

**PR 416 (blog sorting)**: does not touch the share page. It changes `BlogController`, `BlogHelper`, `BlogPost`, the blog index view, blog-only classes in `_blog.scss`, the blog notes in `docs/app_map.yml`, and tests. `BasePublicController`, the public layout, the routes and `rack_attack.rb` are not in it.

**CI on this head** (GitHub API, 19:20Z): every workflow that has finished is green, among them CI (RSpec, Playwright, Vitest, RuboCop), Lint, PR gates and Secret scan. Only iOS UI is open: attempt 1 got no macOS runner and ran no step, and attempt 2, the one automatic re-run, has been queued since 19:19Z. If it gets no runner either, the gate goes red: re-run iOS UI by hand, then the gate (`docs/ci.md`). I ran no tests locally this round.

**Hard stop**: `gate_integrity` stays, for the one new `privacy` entry in `docs/feature_flags.yml` (unchanged). This approval does not clear it. The approval is the orchestrator's log line of 2026-12-21; the releaser re-checks it.

**Optional** (carried over)
- The trips journey needs its own change: use `submitForm` for that Save, as QA suggests. The cause of its round 2 failure is still unknown.
- For S2F-162: in-app links to a share page should be full page loads, and `/c/` links should not be unfurled (Privacy items 1 and 2).

Review-only principles (the card's diff is unchanged, so these stand from rounds 4 and 5): 1 ok; 2 ok; 3 n/a; 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 ok; 12 ok.

## Privacy
Verdict: pass (privacy-auditor, 2026-12-22, f5ff5f3b...073741f5). HIGH 0 / MEDIUM 0 / LOW 2, both latent until a page hands out a link (S2F-162).
1. LOW `app/jobs/unfurl_link_job.rb`: a share link pasted into a post would be unfurled and its title and description (name, size, date, city) kept after the catch turns private. Do not unfurl this app's own `/c/` URLs. Before or in S2F-162.
2. LOW `app/views/catch_shares/_private_address.html.erb:6`: `turbo-root` covers links leaving `/c/`, not Turbo visits into it, so analytics loaded in the app could report the token URL. Add `<meta name="turbo-visit-control" content="reload">`, or make S2F-162's links full page loads.
- Judge's Back-button note: closed for every link on the page and its 404 (read in code, not reproduced in a browser with real analytics).

## Conflicts
Verdict: resolved (2026-12-22, main `d7f2b7eb` merged into the branch as `baa0291e`)

History: round 1, main `32868fd3` merged as `42110f1d`. Round 2, main `95300df5` as `9c3a1f43`. Round 3, main `7d1dca60` as `51edae23` (`e2e/journeys.spec.ts` conflicted, both sides kept) plus `882c0f22`, one spec line naming the `catch_shares/ip` throttle for main's new guard. Round 4, main `5fca45fa` as `59c3df1c`. All resolved, catch-up not clean in those four. Round 5, this one.

No conflict and no hand edits. Main brought in only PR 428, records under `work/`; no file of this card changed on both sides.

Quick checks on `baa0291e`, after the push: `bin/app-map --check` pass; the card's service, request, throttle, block, sitemap and routing specs: 1,197 examples, 0 failures. `bin/verify --fast`, `bin/lint` and `bin/e2e` were not run again, since only `work/` files came in. `CI gate` on this head not read.

Catch-up: clean
Old base `5fca45fa99854271efbf3f36592885b9bf35b838`, old head `59c3df1c2ffb951dc9c730064c96b147eae5f481`, new main `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`, new head `baa0291efe4c01474b432310e0519125043136f0` (`bin/catch-up-check`, exit 0, no reasons).

## QA
Round 1, 2026-12-22, on `42110f1d`; QA then pushed `64a2f73d` (specs only), so risk needs scoring on the new head.

Verdict: pass (the card's criteria). This is not a merge signal: `CI gate` was red on `42110f1d` and had not been read on `64a2f73d`.

| # | Result | Evidence |
| --- | --- | --- |
| 1 page and preview | pass | `catch_shares_spec.rb` "what it shows"; `catch_share_spec.rb` names and titles; e2e "a signed-out visitor opens the link and reaches sign-up", desktop and mobile; screenshots looked at: mobile page, desktop 404 |
| 2 one 404 for every closed state | pass | "answers 404 when ..." (body compared with a made-up token's), "works again once public or allowed", block spec, age boundary in the service spec; e2e "turning the catch private kills the link"; new: real flag values, revalidation after going private |
| 3 place | pass | request and service spot matrices, `location_privacy_sweep_spec.rb`; e2e "a private spot is only ever a secret spot"; new: contents of the iOS layout |
| 4 headers, analytics, crawlers | pass | header, analytics, robots and sitemap specs; e2e 404 page test. No real analytics script was loaded in a browser |
| 5 throttle | pass | `catch_share_throttle_spec.rb`: 121st request, suffix, slash, double slash, HEAD |
| 6 sign-up source | pass | "a sign-up after opening the page is recorded as catch_share", dead link, DNT, signed-in member; new: Global Privacy Control |

- Added to `spec/requests/catch_shares_spec.rb`: the flag's real stages (unset, admins, off, on), no "not modified" after the catch goes private, iOS layout contents, GPC. Each failed when the rule it covers was removed.
- Ran: the card's service, request, throttle, sitemap and block specs on the real clock and under `utc-midnight`, `month-end`, `year-end`, `leap-day` (110 examples each, before the new ones; `catch_shares_spec.rb` again under all four with them, 42 each); `spec/routing` 1,083; shared-catch e2e 13 passed, setup and a temporary screenshot test included; `bin/verify --fast` pass; `bin/spec-for --no-system` 64 examples, 0 failures.
- `Tests accompany code`, `RSpec` (holds the changed-lines gate) and `Changed JS lines are tested` were green on `42110f1d`. No mutation check appears there; the diff touches no file in `config/mutation.yml`.
- Flag off: every link is the same 404. The iOS app itself was not run (`ios: false`).

### Trips journey failure on `42110f1d` (`e2e/journeys.spec.ts:662`, mobile): cause not found
- Not reproduced: the journey 15 of 15 (4 workers), an instrumented copy 18 of 18 at 1x, 4x and 8x CPU throttling, and 444 cycles of choose spot, Add Spot, choose spot, Save with the submission stopped in the page (1x to 10x): no lost click.
- A used-up flash or a cached page does not fit the code: on the web `TripsController#create` answers the POST with a Turbo Stream that carries its own `flash.now`. There is no redirect and no second request; the logged runs showed one POST, 200, then the streams.
- "Path /trips" does not show that the trip was saved: the new-trip form opens in a frame on `/trips`, so the path is the same before Save. The failure cannot tell a click that sent nothing from a request with a failed, late or missing answer. The test uses a bare `click()` there, not `submitForm`, which would tell them apart.
- The job log's Postgres output shows no error from a trip insert. Other journeys finished during the 10-second wait, so the whole server was not stalled.
- The trace and server log are in artifact 17537998905 (run 51039654242, kept 7 days); its host is blocked here. `log/test.log` in it would show whether `POST /trips` arrived.
- Test left unchanged. Suggested for its own card: use `submitForm` for this Save. I-081 is the same journey with a different stall.

## Visual
Round 1, 2026-12-22. Baseline `origin/main` `32868fd3`, branch `64a2f73d`, same scratch database, `FEATURE_CATCH_SHARE_LINK=on`. Compared twice.

Verdict: pass

**Against main** (desktop 1280, phone Pixel 7 412): `/`, `/discover` signed out; `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/fish`, `/faq`, `/fishing-spot-finder`, `/blog`, `/email_enroll` signed in; `/admin`. 30 of 30 passed in both runs (threshold 1% of pixels). Because the shared head partial changed, `/faq`, `/fish`, `/fishing-spot-finder` and the ordinary 404 (`/fish/no-such-fish`) were also compared signed out: 0 pixels differ. No differences to classify. Maps, charts and `time` elements are masked by the suite.

**New page, no baseline** (`/c/<token>`), at 1280, 412 and 320 px, light and dark, looked at in screenshots and measured:
- Normal catch, no size and no display name, a long species, angler and city name, and a 100-letter angler name with no spaces: all wrap inside the column; no overlap, clipping or sideways scroll at any width (measured on all 30 captures).
- The button is a filled Material pill, 48 px high (60 px at 320 px, where its label takes two lines). Text and borders follow the theme in dark mode.
- The 404: same layout as the ordinary 404, light and dark.
- Phone width only: a signed-in member's header, and the page under the iOS app's user agent (no web header or footer). Neither shows a problem. Not run in the real iOS app.

**Seen, not caused by this card**: on a phone, the signed-out public header wraps "Get started" to a second line against the logo and squeezes the logo to an oval (34 x 40 px). `/faq` and `/fish` on main measure exactly the same. It is the first thing a visitor with a shared link sees, so it may deserve its own idea.

**Wording, optional**: an unnamed angler reads "Caught by A Spot2fish angler", capital A mid-sentence. The card gives that name; the preview title already lowercases it.

Screenshots: `tmp/visual/S2F-160/` (`baseline/`, `branch/`, `guest-main/`, `guest-branch/`), and `/mnt/project-files/catch-share-link/share-page-desktop.png` and `share-page-phone.png` (2x).

## Risk
Round 5, 2026-12-22, head `baa0291efe4c01474b432310e0519125043136f0`, base `origin/main` `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22` (`work/` files only).
History: round 1 (`64a2f73d`): hard_stop/high, 62/62, `gate_integrity` only, gate success; rounds 2 to 4 (`9c3a1f43`, `882c0f22`, `59c3df1c`): same score, gate still running when read.

Verdict: hard_stop

- Tier high, 65 structural points: auth 20 and config 15 (`config/initializers/rack_attack.rb`), routes 5 (`config/routes.rb`), size 25 (1,210 lines, 27 files).
- Changed-line coverage 100% (62/62), tier needs 95%. Branch arms 16/16.
- Hard stop, the only one: `gate_integrity`, `docs/feature_flags.yml`, the one appended `catch_share_link` entry (`class: privacy`). `## Log` records Scott's approval on 2026-12-21; the releaser re-checks it, this score does not clear it.
- Test gaps: none. The added and removed lines against main are the same as in round 4.
- CI on the head, read 2026-12-22 20:16Z: `CI gate` **still running**, not green. No check has failed; RSpec (system and non-system), Playwright, XCUITest and some others have not finished. Do not release until `CI gate` reads success on this head; a failed gate makes this `red`.
- Local run: a subset (card specs, `catches_spec.rb`, `rack_attack_throttles_spec.rb`, `spec/routing`): 1,339 examples, 0 failures. The whole suite is left to CI.

Not gaps, still open:
- Catch-up is not clean (`## Conflicts`); `## Review` round 6 approved `59c3df1c`, the same patch as this head.
- The two LOW privacy findings are due before or with S2F-162 (`## Privacy`).
