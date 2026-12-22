---
id: S2F-160
title: A shared catch link opens a no-login page for that catch, and stops working the moment the catch should be hidden
status: in_qa        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 1, refine: 1 }
risk: null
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

Round 1, 2026-12-22, `f5ff5f3b..073741f5f03a9c771f714febc487b61a6d0978c7`.

Verdict: changes

One finding, and it needs no code change. I found no blocking problem in the diff.

1. **`CI gate` is red on the head** (run 51022636713; the failing workflow is iOS UI, run 51022636556). A red gate is `changes` whatever the cause (`docs/ci.md`, `docs/agent_workflow.md` "CI: one signal"). The cause is confirmed as no macOS runner: both attempts of `XCUITest (app + dev server)` ended `cancelled` with 0 steps and no runner name, and the latest attempt's annotation reads "The job was not acquired by Runner of type hosted even after multiple attempts". The gate's own table lists iOS UI as the only FAIL and 11 workflows as pass. So no iOS UI test has run on this diff, which edits the catch form and a head partial the app layouts use.
   Done looks like: someone with Actions write access re-runs iOS UI run 51022636556, then gate run 51022636713, and `CI gate` is `success` on `073741f5`. If the head has not moved, only the gate needs checking again, not the code. If an iOS test runs and fails, that is a new finding.

**Leak checks** (scratch clone of the head)
- Private spot, no display name, opened as guest, member, owner and admin, in web and iOS layouts: no email-derived name, spot name, notes, address, free-text location, city, state, coordinates or plain record ids in the HTML.
- Removing each rule in turn (public, under review, block, smoke account, under 18, the age boundary, suspension, display name, `publicly_listed`, token purpose, `no-store`, `Referrer-Policy`, forced HTML, signed-out-only ref, `skip_analytics`, `turbo-root`, the form's hidden 0) made at least one spec fail: 17 of 17.
- Throttle: `/%63/`, `/C/`, `/c%2F` and `/./c/` do not reach the page; `//c/` and `/c//` do and are counted.
- The card's specs, `catches_spec`, the block and sitemap specs and `spec/routing`: 1,324 examples, 0 failures. Brakeman 0 warnings, app map OK. Playwright was not run here; it is green in CI.

**Hard stop**: `gate_integrity` stays, for the one new `privacy` entry in `docs/feature_flags.yml` (appended, no stage field, no other edit). The approval is the orchestrator's log line of 2026-12-21; the releaser re-checks it.

**Scope**: the `catches/_form` lines are needed for criterion 2 (turning a catch private must work) and are not behind the flag. S2F-166 carries the same lines and merges first, so this PR then needs a catch-up. The `layouts/_turbo_meta` change follows the judge's audit note.

**Optional**
- For S2F-162: `turbo-root` covers links leaving `/c/`, not links into it. A Turbo visit from an app page that already loaded analytics could report the `/c/` address, so any in-app link to a share page should be a full page load (`data-turbo="false"`). Read from the code, not reproduced; no page links there yet.
- The token's payload decodes to the catch id, and the token is in the canonical and `og:url` tags. The plain id is not in the HTML and the id opens nothing without the signature, so I accept it.
- `/privacy-audit` has not been run yet; it is due at gate 2.

Review-only principles: 1 ok; 2 ok (`CatchShare#place` starts from `Spot.publicly_listed`); 3 n/a (no check disabled); 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok (guards that were green from the start are declared in `## Dev`); 10 ok (blocks both ways, `under_review?`); 11 ok (Playwright journeys at desktop and phone width, with an overflow check; no system spec); 12 ok (tokens filtered from logs; only the repo's usual dated decision notes name the owner).

## Privacy
Verdict: pass (privacy-auditor, 2026-12-22, f5ff5f3b...073741f5). HIGH 0 / MEDIUM 0 / LOW 2, both latent until a page hands out a link (S2F-162).
1. LOW `app/jobs/unfurl_link_job.rb`: a share link pasted into a post would be unfurled and its title and description (name, size, date, city) kept after the catch turns private. Do not unfurl this app's own `/c/` URLs. Before or in S2F-162.
2. LOW `app/views/catch_shares/_private_address.html.erb:6`: `turbo-root` covers links leaving `/c/`, not Turbo visits into it, so analytics loaded in the app could report the token URL. Add `<meta name="turbo-visit-control" content="reload">`, or make S2F-162's links full page loads.
- Judge's Back-button note: closed for every link on the page and its 404 (read in code, not reproduced in a browser with real analytics).

## Conflicts
Verdict: resolved (2026-12-22, main `32868fd3` merged into the branch as `42110f1d`)

History: round 1, 2026-12-22, S2F-166 (PR 409) merged first.

Git merged every file without a conflict and nothing was edited by hand. Files both sides changed:
- `app/views/catches/_form.html.erb`: both added the same hidden `0` lines before the share box. One copy, now main's, so the file has left this card's diff.
- `spec/requests/catches_spec.rb`: both added "turns a shared catch private when the box is unticked on the edit form". One copy, plus S2F-166's criterion 2 specs. Also out of this card's diff.
- `e2e/journeys.spec.ts`: main added the "unticking share" journey, this card the shared-catch journeys. Both kept.
- `docs/app_map.yml`: main changed the catches notes, this card added the `catch_share` feature. Both kept.

Quick checks on `42110f1d`: `bin/verify --fast` and `bin/lint` pass; the card's request, service, throttle, block, sitemap and routing specs plus `catches_spec.rb`: 1,327 examples, 0 failures. The shared-catch, "unticking share" and trips journeys also pass locally on desktop and phone (`bin/e2e`, 10 of 10; Chromium 1243, CI uses 1255).

`CI gate`: **red on `42110f1d`** (run 51039654283). iOS UI (run 51039654153) got a macOS runner this time and passed. The one failure is Playwright in CI run 51039654242: `e2e/journeys.spec.ts:662` "trips: create with spots, only the creator can delete, invites send nothing" [journeys-mobile], "expected flash Trip was successfully created. is not on the page" (path /trips, no flash, no form errors); 220 passed. The merge changed no app code compared with `073741f5`, where Playwright was green, and the test touches nothing of this card. Cause not found: the trace could not be downloaded here. I-081 is about the same test but a different stall (second spot row), so it does not clearly cover this. Not re-run, per `docs/ci.md`.

Catch-up: not clean
Old base `f5ff5f3b681201018b1ea96ef9b90713f18943f9`, old head `073741f5f03a9c771f714febc487b61a6d0978c7`, new main `32868fd34af35c3f2d7f2049b9a4a2ede212a5ab`, new head `42110f1da717cf0b2853f346bc56551724e9a0a9`. Reasons from `bin/catch-up-check`:
- main changed `app/views/catches/_form.html.erb`, `e2e/journeys.spec.ts` and `spec/requests/catches_spec.rb`, which the card's diff touches
- the card's diff of those three files differs after the catch-up
- (registry `docs/app_map.yml` changed on both sides: allowed)
