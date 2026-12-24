---
id: S2F-160
title: A shared catch link opens a no-login page for that catch, and stops working the moment the catch should be hidden
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
- 2026-12-24 visual: batch B pass (round 1) at `5902bbc5` (PR 440) against main `8b39db92`: flag off nothing changed, blog pages included; flag on, the shared page and the unavailable page right; desktop and phone, light and dark
- 2026-12-24 visual: batch B pass (round 2) at `c6ecf496` (PR 440) against main `1ff45dca`: flags off nothing changed; public page and unavailable page right; desktop and phone, light and dark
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
- 2026-12-22 conflict-resolver: resolved (round 6): main `6410a451` (S2F-170) merged as `5bb9f466`, no textual conflicts, no hand edits; no-store and turbo-root kept, no reload loop in Chromium; quick checks and journeys pass; catch-up not clean (`_turbo_meta`, `e2e/pages.spec.ts`)
- 2026-12-22 reviewer: changes (round 7) on `5bb9f466`, 1 finding: `CI gate` red at 21:27Z only because iOS UI got no macOS runner on both attempts; re-run iOS UI by hand, then the gate. Code approved, no edit needed: S2F-170 does not weaken no-store, turbo-root or the analytics skip; the dead-link reload gap is latent and must be settled in S2F-162 (`data-turbo="false"`); `gate_integrity` stop still stands
- 2026-12-22 qa: pass (round 2) on `5bb9f466`: all 6 criteria by specs, e2e and the running app, desktop and phone; no tests added, head unchanged; one minor phone layout note (very long one-word city), not blocking; `CI gate` still red at 21:46Z (iOS UI cancelled)
- 2026-12-23 conflict-resolver: PR 408 head `5bb9f466` merged as `0beba049` into `card/S2F-160-161-162-167-batch` (head `3787444d`, on batch A `aee1f63f`); conflicts in `docs/feature_flags.yml`, `e2e/route_coverage.yml` and the e2e backdoor (`backdoor.rb`, `commands.rb`) with S2F-172, both sides kept; quick checks and journeys pass; original branch untouched
- 2026-12-23 reviewer: changes in batch B (PR 440, head `baa0a02e`), 1 finding: `CI gate` red from the known trips date bug on phones (S2F-185) and iOS UI without a result; code approved, no edit needed
- 2026-12-23 qa: pass (batch B) on PR 440 head `baa0a02e`: the four cards together in the running app, desktop and phone, light and dark; no tests added; `CI gate` red only on the known mobile trips journey, iOS UI still running
- 2026-12-23 conflict-resolver: batch B (PR 440) caught up with batch A `a46a1e43` and main `a290526f` (PR 438): head `e623edc7`; one conflict, `spec/services/personal_bests/change_spec.rb`, both sides' examples kept; `application.css` limit back to 21,000 (it is 20,853); quick checks and journeys pass, trips included; catch-up not clean
- 2026-12-23 reviewer: approve in batch B (PR 440, round 2, head `e623edc7`), 0 findings: `CI gate` green with iOS UI; catch-up with main `a290526f` leaves this card's lines unchanged
- 2026-12-23 risk-scorer: batch B (PR 440, head `e623edc7`, base `a46a1e43`): hard_stop/high (`gate_integrity`, the flag entry only), changed lines 150/150, 0 gaps, `CI gate` success; for Scott to merge, after PR 437
- 2026-12-24 conflict-resolver: batch B (PR 440) merged with `main` `8b39db92`, head `5902bbc5` pushed, PR base now `main`. One real conflict (`app/controllers/catches_controller.rb`); a catch sent twice (S2F-200) keeps its Share button. Catch-up not clean; quick checks and mapped browser tests passed.
- 2026-12-24 reviewer: approve in batch B (PR 440, round 3, head `5902bbc5` on main `8b39db92`), 0 findings, `CI gate` green; no unscrubbed copy through a share link; `main` has moved to `eda10b87` and conflicts in `docs/feature_flags.yml`, so one more catch-up is needed
- 2026-12-24 qa: pass (round 4) in batch B (PR 440, head `5902bbc5` on main `8b39db92`), flag on, admins and off; a public catch sent twice keeps its Share button. Main has moved to `eda10b87`, so a new head follows
- 2026-12-24 risk-scorer: batch B (PR 440, head `5902bbc5`, main `8b39db92`): hard_stop/high (`gate_integrity`, the flag entry only), changed lines 151/151, 0 gaps, `CI gate` success; `main` is now `eda10b87` and conflicts, so the next head needs a re-score
- 2026-12-24 conflict-resolver: batch B (PR 440) merged with `main` `43a3cb5b` (S2F-210, S2F-211), head `9ebe1f3b` pushed. Three list conflicts, both sides kept; block rules and the catch card agree. Catch-up not clean; specs, app map and `bundle-audit` passed, slower checks after the next commit.
- 2026-12-24 reviewer: approve in batch B (PR 440, round 4, head `a7aedb57` on main `43a3cb5b`), 0 findings, `CI gate` green; S2F-169's flag paths, folded in, still need Scott's yes
- 2026-12-24 reviewer: batch B (PR 440) `Diff identity: same` on `c6ecf496` (main `1ff45dca`), approve kept; `CI gate` still running when read (08:20Z)
- 2026-12-24 qa: pass (round 5) in batch B (PR 440, head `c6ecf496` on main `1ff45dca`), flag on, admins and off; deleting a shared catch with the question on, blocks, and the photo during and after a location scrub all as they should be
- 2026-12-24 risk-scorer: batch B final (PR 440, head `c6ecf496`, main `1ff45dca`): hard_stop/high (`gate_integrity`, the appended flag entry only), changed lines 153/153, 0 gaps, `CI gate` success; for Scott to merge
- 2026-12-24 release-watcher: **not released**. `CI gate` on `main` (`dd84b2cd`) failed at about 15:40Z only because iOS UI got no macOS runner (two attempts). Production stays on v300 (`1b987bb3`). Fix idea I-152; needs Scott to re-run iOS UI, then `CI gate`
- 2026-12-24 release-watcher: **released** as v302 (21:51:59Z, `a2e98804`, with PRs 455 and 446); post-deploy gate success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51673443433), Sentry watch healthy to 22:23:36Z (weak evidence: no error event since 12-17). Flag `catch_share_link` left off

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

Round 7, 2026-12-22, head `5bb9f46659877067274673a3ed57f4c3155866fb`, base `origin/main` `6410a45136fefe575df89ca0803b29acdd0b323e` (main's tip when read).
History: round 1 (`f5ff5f3b..073741f5`), changes: `CI gate` red, iOS UI got no macOS runner; no code problem. Round 2 (`32868fd3..42110f1d`), changes: `CI gate` red, trips journey failed on mobile; no code problem. Round 3 (`32868fd3..64a2f73d`), approve, gate green. Rounds 4 to 6 (`95300df5..9c3a1f43`, `7d1dca60..882c0f22`, `5fca45fa..59c3df1c`), approve (code), gate pending when read. Then `Diff identity: same` on `baa0291e` (main `d7f2b7eb`).

Verdict: changes. The only reason is the red `CI gate`; the code is approved as it stands and needs no edit.

1. **`CI gate` is `failure` on this head** (run 51167691702, completed 21:27:48Z). Its log names one cause: iOS UI (run 51167691694). Both attempts were cancelled with "The job was not acquired by Runner of type hosted", with no step run, so the iOS tests have no result for this head. The other 11 workflows that apply passed on attempt 1. The one automatic re-run is used up.
   Done: iOS UI re-run by hand and green, then the gate re-run and `success` on `5bb9f466` (`docs/ci.md`, "No macOS runner"). If the head has not changed, this finding then closes with no new code review.

**The card's diff**: its added and removed lines are the same as in round 6. Only the context around the hunk in `layouts/_turbo_meta.html.erb` and one position in `docs/app_map.yml` moved. The merge has no hand edits.

**Interaction with S2F-170** (read in the code and in Turbo 8.0.23's source; I ran no tests or browser)
- `no-store`: kept on the page and its 404. `PrivacySignal` runs first and only appends to `Vary`; `keep_out_of_indexes_and_caches` does not touch `Vary`. `BasePublicController`'s ETag now includes the signal, which changes nothing here, since nothing of these answers is stored.
- Analytics: `skip_analytics` still leaves it out on both, with or without a signal. The two conditions are joined with "and", so neither weakens the other.
- `turbo-root`: independent of the tracked tag. Turbo reads the root from the page being left, so links from `/c/` to other pages are full page loads, as before, and drop any old script.
- Tracked tag: rendered by the shared partial on the share page and its 404 like everywhere else, so it differs only when the signal itself changed. That gives one full load, after which the tags agree: no loop. This matches what the resolver saw in Chromium.

**The resolver's gap (Turbo visit to a dead link just after the signal changed)**: real, not blocking, not caused by this card.
- Cause: Turbo compares tracked tags only when it renders a successful page (`PageRenderer`). A 404 goes through `ErrorRenderer`, which swaps the page without that check. So it applies to every 404 in the app and belongs to S2F-170.
- Limit here: the 404's head carries `turbo-root` `/c`, so the next link out of `/c/` is a full page load and drops the script.
- Not reachable from the app today: nothing in `app/` or `lib/` links to `/c/`, and opening a link from a message is a full page load.
- **It must be settled in S2F-162.** An analytics script already loaded in the tab could report the `/c/` address, token included. The `turbo-visit-control` tag suggested in Privacy item 2 is not enough: Turbo skips that check on a 404 too. Use the item's other option, `data-turbo="false"` on every link to `/c/`.

**Hard stop**: `gate_integrity` stays, for the one new `privacy` entry in `docs/feature_flags.yml` (unchanged). This review does not clear it. The recorded approval is the orchestrator's log line of 2026-12-21.

**Optional**
- A health idea for S2F-170's gap on 404 pages in general.
- The trips journey needs its own change: use `submitForm` for that Save, as QA suggests. The cause of its round 2 failure is still unknown.
- For S2F-162: `/c/` links should not be unfurled (Privacy item 1).

Review-only principles (the card's diff is unchanged, so these stand from rounds 4 and 5): 1 ok; 2 ok; 3 n/a; 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 ok; 12 ok.

### Batch B, catch-up (2026-12-24)
Diff identity: same. Old `43a3cb5bf2f5ca5f630e6e55a4b47d9726047fdb..a7aedb570493c1e5d539309794489d2003bbda68`, new `1ff45dca9b6d050452b9a5566343c58056ef0077..c6ecf4964d3f91659c220a7ff6935299b089773e` (PR 440). `bin/catch-up-check`: clean, exit 0; the two diffs are byte for byte the same apart from `index` lines. Main brought 9 files, all under `work/`; the merge has no hand edits.
Verdict: approve, kept from round 4. `CI gate` was still running on the new head at 08:20Z; it must be `success` there before the merge. Scott's yes for S2F-169's flag paths and the `gate_integrity` stop stay open.

### Batch B, round 4 (2026-12-24)
Verdict: approve, 0 findings. PR 440, head `a7aedb570493c1e5d539309794489d2003bbda68` on `main` `43a3cb5bf2f5ca5f630e6e55a4b47d9726047fdb`. `CI gate` is `success` on that exact head, all 12 workflows that apply, iOS UI included.
**For Scott's yes**: commit `a7aedb57` folds S2F-169 into this PR (four paths in the `catch_share_link` flag entry). S2F-169 is still `proposed`, and the judge ruled it needs its own yes from Scott; it is also one path wider than that ruling (`catch_form_from_phone.rb`). The paths are right. This review does not clear the `gate_integrity` stop.

- **Merge `9ebe1f3b`** (`bin/catch-up-check`: not clean, exit 1): 68 of 69 files have the same added and removed lines; the other is the backdoor command list, which holds both sides. S2F-210 and S2F-211 do not touch the catch card or the share page, which already refuses a block in either direction and never names a spot under review.
- **Rescue**: only the `photo` action, only the two new errors, none of their parents. Taking either one out fails its spec with exactly that error. `show` is unchanged. `IntegrityError` also covers a rendition damaged on its way to storage; the next request stores it again.
- **Headers**: the same as the other closed links: empty 404, `noindex, noarchive`, `private, no-store`, `strict-origin` (asserted by both new specs).
- **A checksum that stays wrong**: the quiet 404 is acceptable. The app's own way to get there, a scrub that fails after rewriting the file, already reports the blob id to Sentry, from the job and from the rake task. A missing file is just as quiet today. See Optional.
- App map note: true now. Tests were committed before the fix.
- Ran in a scratch copy: 1,894 examples (system specs left to CI), 0 failures, 14 pending; 50 Playwright journeys (share, delete, trophies, blocks), all passed.

**Optional**: a file damaged in storage itself would now give no signal here, where the 500 used to reach Sentry. One warning line for `IntegrityError` alone, with the blob id and never the token, would keep it.

Review-only principles (what is new): 1 ok; 2 n/a; 3 n/a; 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 n/a; 12 ok

### Batch B, round 3 (2026-12-24)
Verdict: approve, 0 findings. PR 440, now onto `main`: head `5902bbc57a08e0eadc27ffc7ee32e33fca619a1b`, base `8b39db9287df7c398412a87786a420c6188d9db4`. `CI gate` is `success` on that exact head, iOS UI included.
**It cannot merge as it stands**: `main` has moved to `eda10b87` (S2F-210) and `docs/feature_flags.yml` conflicts. The catch-up makes a new head, which needs its own diff check and its own green gate.

- **Merge** (not clean by `bin/catch-up-check`, exit 1): 65 of 69 files have the same added and removed lines as against `a46a1e43`. The other four are the ones the new commit touches; the only hand-resolved place is where `CatchesController` includes `CatchCards`.
- **New commit** (`5902bbc5`): right. `CatchFormFromPhone` brings `CatchCards` in, so the controller still has it. A catch sent twice answers through `respond_with_saved_cards`: card, PB chip and Share button together, by the rules as they are at that moment. JSON answers, the iOS app's redirect and the lost race are unchanged. The new spec fails with the old answer put back. Test and code came in one commit, so there is no red commit in the history.
- **Photo jobs of `main`** (`ScrubPhotoLocationJob`, `DiscardPhotoVariantsJob`): no window found in which a share link serves a location. It never sends the original; its copy is made with `strip`, so a copy made from bytes not yet scrubbed is clean too. Tried with a JPEG carrying GPS: before the scrub, during it, after it, after the discard, and with the jobs landing in the middle of a request. No answer had EXIF, GPS or XMP, and no file was left without a row. The HEIC fixture with GPS cannot be decoded by ImageMagick here, so HEIC was only read in the code.
- Ran in a scratch copy: 2,573 examples (system specs left to CI), 0 failures, 20 pending; 52 Playwright tests (blog, share, logbook, personal bests, privacy signal), all passed; `application.css` 20.9 of 21.0 kB.

**Optional**
- `app/controllers/catch_shares_controller.rb:26-31`: while a photo is being re-scrubbed, one request can answer 500 (`ActiveStorage::IntegrityError`) instead of the photo: the file is already rewritten and the request still holds the old checksum. Reproduced; nothing leaks and the next request works once the job has saved the checksum. It needs an upload whose own scrub failed, so it is rare. Done: add that error to the rescue, together with `InvalidForeignKey` (S2F-161, optional 2).
- `docs/app_map.yml:1239`: "never drop the row" is no longer true of the whole app, since the discard job drops it. That is safe: `CatchShare#kept?` removes a file that arrives late. The note could say so.

Review-only principles (what is new): 1 ok; 2 n/a; 3 n/a; 4 n/a; 5 ok; 6 n/a; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 n/a (no new UI); 12 ok

### Batch B (2026-12-23)
Verdict: approve, 0 findings (round 2). PR 440, head `e623edc702200d3534ae75499a6b89cf253df599`, base `a46a1e437d29a0fedd8daa28717efb287cad6673` (PR 437, with main `a290526f`). `CI gate` is `success` on that exact head: all 12 workflows that apply passed on attempt 1, iOS UI included.
History: round 1 on `baa0a02e` (base `aee1f63f`), changes for one reason, a red `CI gate` (trips date bug on phones, iOS UI without a result); code approved. Closed: S2F-185 is in the base and iOS UI passed. The round 1 results below still stand.

**Catch-up `baa0a02e..e623edc7`**
- Diff identity: every added and removed line of the batch is the same, in the same order, as in `aee1f63f..baa0a02e`, except one: `script/bundle_budget.mjs` sets `application.css` back from main's 21,100 to 21,000. `bin/catch-up-check` says "not clean" (one conflict, eight files changed on both sides), so this was read and run, not carried over.
- Budget: a tightening. The stylesheet fits (20.9 of 21.0 kB) with the trip forecast styles in it.
- `PersonalBests::Change`: main's `by_weight` and S2F-162's load-once list are both there. Undoing the ranking argument, the list, or its reset each fails a spec. `change_spec.rb` holds both sides' examples.
- `CatchesController#show` is unchanged: `for_viewer`, then `offer_share`.
- Share button with the new ranking, tried in a throwaway spec: a first weight-only catch moves the chip between two other cards. The save's answer replaces both, each with its Share button and the right chip; a private catch gets no button; deleting the catch moves the chip back the same way. Main did not change the catch card itself.
- Ran in a scratch copy: 2,237 examples, 0 failures, 14 pending (Azurite, green in CI); 327 JS tests; 56 Playwright tests (blog, share, personal bests, trips, privacy signal), all passed, with an older Chromium than the new Playwright version asks for. CI used the right one.

**Round 1**
- This card's lines all survived. The hand-merged flag entry, route coverage and backdoor lists hold both sides.
- With S2F-168 and S2F-170: a visit to a working link goes through `SignupRef`, so the signal also stops and forgets the word `catch_share`; `no-store` stays, `Vary` names both signal headers. In Chromium with `DNT: 1`, Turbo visits into and out of the page load it once more in full, then stop: no loop.
- New stylesheet and long-city wrap: see S2F-162's Batch B note.
- Hard stop `gate_integrity` (`docs/feature_flags.yml`) is not cleared by this review.

## Privacy
Re-checked 2026-12-24 at PR 440 head c6ecf496 on main 1ff45dca: **pass**, 0 new findings; the 2 earlier LOW ones stand (Google Analytics outbound clicks, Sentry token = I-133). Recorded by the orchestrator.

Verdict: pass (privacy-auditor, 2026-12-22, f5ff5f3b...073741f5). HIGH 0 / MEDIUM 0 / LOW 2, both latent until a page hands out a link (S2F-162).
1. LOW `app/jobs/unfurl_link_job.rb`: a share link pasted into a post would be unfurled and its title and description (name, size, date, city) kept after the catch turns private. Do not unfurl this app's own `/c/` URLs. Before or in S2F-162.
2. LOW `app/views/catch_shares/_private_address.html.erb:6`: `turbo-root` covers links leaving `/c/`, not Turbo visits into it, so analytics loaded in the app could report the token URL. Add `<meta name="turbo-visit-control" content="reload">`, or make S2F-162's links full page loads.
- Judge's Back-button note: closed for every link on the page and its 404 (read in code, not reproduced in a browser with real analytics).

## Conflicts
Verdict: resolved

Batch B (PR 440: S2F-160, 161, 162, 167) merged with `main` `43a3cb5b` (PR 448 S2F-210, PR 449 S2F-211), 2026-12-24. New head `9ebe1f3b`, pushed normally. Three text conflicts, each both sides adding to the same list; no app code edited by hand. The cards' own lines are the same before and after in 68 of 69 files.

- `docs/feature_flags.yml`: main's entries exactly as they are, `catch_share_link` after `delete_confirm`.
- `e2e/support/backdoor.rb`, `e2e/support/backdoor/commands.rb`: main's `trophy_catch`, then our `shared_catch`. The second is the one file that differs: the list's shared line now also carries `trophy_catch`.
- `docs/app_map.yml`, `e2e/journeys.spec.ts`, `spec/requests/catches_spec.rb`: merged by git, both sides kept.

Meaning, read by eye:
- Catch card: S2F-210's delete confirm is on `catches/edit.html.erb`, the Share button on `catches/_catch.html.erb`. They share the card's frame but never show together, and neither touches the other's markup.
- Blocks: S2F-211 hides comments either way. A share link was already closed either way (`CatchShare#open_to?` with `Block.between?`), page and photo, with specs. The share page shows no comments or trophies. S2F-211 also hides a trophy's spot under review; the share page's place already leaves such a spot out (`Spot.publicly_listed`).
- `application.css`: 20,850 bytes gzipped of 21,000, unchanged; main added no styles.

Checks before the push: both sides' changed specs and their neighbours, 1,981 examples, 0 failures, 14 pending; RuboCop on the changed files; `bin/app-map --check`; `bundle-audit`. Not run on this head, as asked: `bin/verify --fast`, `bin/lint`, Playwright (they run after the next commit), `spec/system`. `CI gate` not read.

Catch-up: not clean
- old base `8b39db9287df7c398412a87786a420c6188d9db4`, old head `5902bbc57a08e0eadc27ffc7ee32e33fca619a1b`, new main `43a3cb5bf2f5ca5f630e6e55a4b47d9726047fdb`, new head `9ebe1f3b9c7b209f39f88e7d7dcb5959eb7f30de`
- merging the old head with the new main conflicts
- main changed `docs/feature_flags.yml`, `e2e/journeys.spec.ts`, `e2e/support/backdoor.rb`, `e2e/support/backdoor/commands.rb` and `spec/requests/catches_spec.rb`, which the card's diff touches
- the card's diff of those five files differs after the catch-up
- registry `docs/app_map.yml` changed on both sides: allowed

History: rounds 1 to 6 (2026-12-22, S2F-160's own branch, mains `32868fd3` to `6410a451`, last head `5bb9f466`), all resolved; then merged into batch B (PR 440, head `e623edc7`); 2026-12-24 batch B onto main `8b39db92` (head `5902bbc5`: S2F-200 overlap, a catch sent twice keeps its Share button), PR base now `main`; then onto `43a3cb5b` (this one).

## QA
Verdict: pass

Round 5, 2026-12-24, in batch B (PR 440), head `c6ecf4964d3f91659c220a7ff6935299b089773e`, on main `1ff45dca`. Flag on unless said.
History: round 1 pass at 42110f1d (QA pushed 64a2f73d, specs only); round 2 pass at 5bb9f466; batch B pass at baa0a02e (2026-12-23) and 5902bbc5 (2026-12-24).

| # | Result | Evidence on this head |
| --- | --- | --- |
| 1 page and preview | pass | Named specs; journey, both sizes. By hand: species, length, weight, date, angler, place and the one button; no notes, bait, weather, time, email, ids or spot details in the HTML or headers; preview title and description name no spot. Unnamed angler: specs |
| 2 one 404 for every closed state | pass | Named specs. By hand, page and photo both 404 when: private by the edit form, "Make private", reported, deleted, account deleted, suspended, smoke account, 18 tomorrow, 14, six bad tokens, either side of a block (that member only). The 404 is the made-up link's page, apart from its own address. Opens for an adult, with no birthdate, at 18 today, signed in as another member or signed out, whether or not the angler is signed in; and again once public, allowed by an admin, unblocked or no longer suspended. Flag off: every link 404. Admins stage: only the admin's catch opens |
| 3 place | pass | Named specs. By hand: private and shared spots read "a secret spot", a public one "Tampa, Florida"; name, address, free-text location, notes, strategy and coordinates never appear. Reported, deleted, missing and smoke-owned spots: specs |
| 4 headers, analytics, crawlers | pass | Named specs and privacy signal tests. By hand: headers right on every dead page and photo. The analytics tag was not switched on by hand this time (carried over from earlier rounds; that code is unchanged) |
| 5 throttle | pass | Named specs. By hand through Redis: the 121st mixed page, slash, `.html` and photo request got 429; another address did not |
| 6 sign-up source | pass | Named specs. By hand, three real sign-ups per size: working link `catch_share`; Global Privacy Control nothing; dead link nothing |

**The batch on this head**
- New on this head, by hand at both sizes: deleting a shared catch with `delete_confirm` on. "Delete this catch? This can't be undone." shows; Cancel leaves the link and photo working; OK removes the card, then page and photo are 404 and the stored file's record is gone. While it was deleted, 147 of 159 photo requests got 404 and 12 got the photo, none an error. With both flags off nothing is asked, and the link dies too.
- New: the photo while the real location scrub ran on a stored original with GPS. With the scrub held half way, four of four requests got an empty 404 with the right headers and the page stayed up; afterwards the photo loads again and the stored file has no GPS. With four visitors asking during 12 scrubs in a row (four such runs), every answer was the photo without GPS or a 404, none an error.
- A block closes the link and photo for the other member, whichever of the two set it. Flag off: no button, no wording, every link a 404.
- Setup: three servers on one scratch database (flag on, admins, off), Chromium 1259 at desktop size and as a Pixel 7. The 8 walks of the last round again, plus 6 new ones: all pass.
- Specs: every spec file the batch changes plus those of S2F-210, S2F-211 and the scrub jobs, 983 examples, 0 failures, 14 pending (they need Azurite; green in CI); the share, catch, block and preview specs at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day, 401 each, 0 failures; 22 JS tests. `bin/e2e`: the share, shared-catch, logbook, delete-confirm, trophy, social (block) and account deletion journeys, 48 passed, setup included.
- `CI gate` is success on this head, iOS UI included. `main` has since moved to `f7c7a08f`, which changes only files under `work/` and merges without conflict.
- Not run: `bin/verify --fast` and `bin/spec-for` on this head; `spec/system` (CI). Not tested: the real iOS app, a real share sheet, Safari, Firefox, Google's real script, previews in real chat apps, `pct:25`.
- No tests added, nothing pushed. Screenshots: `/tmp/qa440/shots/`.

## Visual
Batch B round 2, 2026-12-24. PR 440 (S2F-160, 161, 162, 167), head `c6ecf496`, baseline main `1ff45dca` (with S2F-210 and S2F-211). Same scratch database and port for both. Main was at `1b987bb3` when this was written, with only records added since.
History: round 1 (2026-12-22) pass at `64a2f73d`; batch B round 1 (2026-12-24) pass at `5902bbc5` against `8b39db92`.

Verdict: pass

**Flags off, against main** (desktop 1280, phone Pixel 7 412): nothing changed.
- Standard suite, one run, 23 pages at each width: 45 of 46 passed. The other is `/profiles` on the phone, noise: the order of the anglers is seeded from the sign-in time. `tmp/visual/batch-b-440-r2/suite-off-run1/`
- Compared again with no pixel difference allowed, light and dark: the blog, FAQ, fish and 404 pages, the logbook and seven catch pages, two edit pages, the Trophy Case and six trophy pages, the feed's Catches tab, two profiles. 136 of 136 passed.

**`catch_share_link` and `delete_confirm` on**, the signed-in pages of that list again: only the logbook and the pages of the catches that may be shared differ from main. The edit pages, trophy cards, the feed's Catches tab and the private and reported catches are identical. An angler's own profile differed only by its clock ("about 4 hours ago" became 5) and matches main captured at the same time.

**The page behind the link**, desktop and phone, light and dark, plus 320 px in light:
- With all facts, with only date and place, and with a long angler name: everything wraps inside the column, no overlap, clipping or sideways scroll.
- A catch at a public spot that is under review says "a secret spot", and its trophy card says "Private spot" (S2F-211).
- The unavailable page (private catch, reported catch, bad link) is the ordinary "We couldn't find that page" for all three.

Seen, not from this card: on a phone the signed-out header wraps "Get started" to a second line and squeezes the logo to an oval. Every public page does this.

Photos are drawn, not real ones. Not checked: Safari, the real iOS app, the real share sheet, a real chat preview.

Screenshots: `tmp/visual/batch-b-440-r2/share/{desktop,mobile}-share-*.png`, `tmp/visual/batch-b-440-r2/share/320-*.png`. For Scott: `/mnt/project-files/catch-share-link/final/page-phone.png` and `page-desktop.png`.

## Risk
Batch B, 2026-12-24, final: PR 440 (S2F-160, 161, 162, 167, one release), head `c6ecf4964d3f91659c220a7ff6935299b089773e`, scored against `main` `1ff45dca9b6d050452b9a5566343c58056ef0077`. One score for the whole diff. History: batch B round 1 (`e623edc7`): hard_stop/high, 150/150; round 2 (`5902bbc5`): hard_stop/high, 151/151; `gate_integrity` only both times. Card branch rounds 1 to 5 (PR 408): same stop, 62/62.

Verdict: hard_stop

- Hard stop, the only one: `gate_integrity`, `docs/feature_flags.yml` (one entry, `catch_share_link`, `class: privacy`, appended at the end; 16 lines added, none edited or removed). Scott merges this one himself.
- Tier high, 80 structural points: auth 20 (`concerns/catch_cards.rb`, `concerns/catch_form_from_phone.rb`, `rack_attack.rb`), config 15, dependencies 10 (`package.json`, the CSS build script only), routes 5, jobs 5, size 25. 69 files, 3,565 lines.
- Changed-line coverage 100% (153/153), tier needs 95%. Gaps: none.
- CI on the head: `CI gate` success (completed 08:39:31Z, read 08:48Z; 26 check runs succeeded, none failed). PR 440 reads `clean`.
- Local run: a subset (the batch's non-system specs, `spec/routing`, `spec/lib`, the throttle guard, `catch_client_uuid`, `bite_mode`): 2,045 examples, 0 failures, 14 pending. One branch arm (`unfurl_link_job.rb:52`, no post) is not taken by that subset; CI's merged `RSpec` check passed. System, Azurite and JS tests are CI's.
- S2F-210's confirm step and the Share button: no clash. The confirm is only on the edit page's Delete, not on the catch card. A throwaway request spec with every flag on passed: deleting keeps Share on the card the PB moved to and makes the deleted catch's link a 404.
- `main` is now `f7c7a08f` (PR 458, records); the head needs no catch-up to merge.

Before pressing merge (Scott):
1. PR 440 targets `main`, is mergeable and green at `c6ecf496`. A new head needs a new score.
2. Live even with the flag off: a pasted share link gets a fixed post card and is never fetched (S2F-167); blog and share pages have their own stylesheets; a new `/c/` limit of 120 a minute per address; the `/c/` routes (404 while off).
3. The flag is off unless `FEATURE_CATCH_SHARE_LINK` is set on Heroku (not checked here). It is asked about the catch's angler.
4. Anyone holding a link sees species, size, date, display name, city and state of a public spot, and the photo once screened safe. No expiry; making the catch private is the off switch, and making it public again revives the same link. Copies already fetched by chat apps cannot be recalled.
5. A block only applies to a signed-in viewer: signed out, the blocked person sees the page. The page has no report button.
6. The photo has its file metadata stripped; what the picture itself shows of the place is not checked.
7. Under 18 by birth date: no link. No birth date on the account: may share (your choice of 2026-12-21).
8. Before widening past admins: tap Share in the iOS app on a real phone; check whether Google Analytics measures outbound clicks (it would send a link's token); publish the policy (PR 418, open).
9. Not tested: real share sheet and iOS app, Safari, Firefox, screen readers, real chat previews, the real analytics script, `pct:25`. The privacy audits read the card branches, not the combined batch.
10. Open, rare: deleting a catch in the instant its photo copy is first made can leave the files in storage. The request now answers 404, not 500.
11. The flag entry's `code` list now includes `catch_share/rules.rb`, `catch_cards.rb`, `catch_form_from_phone.rb` and `share_controller.js` (S2F-169).
12. Undo: turning the flag off kills every link and button; item 2's changes need a code rollback. This batch has no migration.

## Release
- Merged: PR 440 (with PRs 408, 412, 413, 415; S2F-169 folded in), `dd84b2cd1e20642aa09921b2caafa152d1e3be59`, 2026-12-24T15:08:58Z, 20 seconds after PR 455 (`f390ae8c`).
- **Failed, never deployed.** Heroku at 15:40Z: still v300, commit `1b987bb3cc8cda39734710af5d2a2e19151c9dcf`; no release time.
- `CI gate` on `main`: failure, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51611577506. The one failed job is `XCUITest (app + dev server)` (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51611577587), "not acquired by Runner of type hosted", attempt 2. iOS UI had passed on the PR head `c6ecf496`; every other workflow on `dd84b2cd` passed.
- Post-deploy gate, Sentry watch and live checks: not run (nothing new is live). Flag `catch_share_link` not touched (off). No migration.
- Undone: nothing. `main` holds code production does not run: release freeze.
- Fix idea: I-152 (release attempt 1). Status: needs_scott.
- **Released**, superseding "never deployed", the freeze and needs_scott above.
  - Heroku: v302, commit `a2e98804c0bee2e1d055304b4944cdc014bd84ba`, created **2026-12-24T21:51:59Z**. It contains `dd84b2cd` (PR 440), PR 455 and PR 446 (S2F-201). Rollback target: v301, commit `1b987bb3cc8cda39734710af5d2a2e19151c9dcf`. No file under `db/` changed: no migration.
  - `dd84b2cd` itself could not deploy: the 17:20Z scheduled smoke run left a red check on it (I-174), after the iOS runner failure.
  - Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51673443433 (curl checks 26 of 26; Playwright 76 passed).
  - Sentry watch: healthy, no regression reasons, to 22:23:36Z. Foreground windows with the same `--since`: 8 min (5 checks, ended 22:01:01Z), 8 min (5, 22:09:19Z), 8 min (5, 22:17:32Z), 6 min (4, 22:23:36Z). No issue seen and no error event since 21:10:15Z. The project shows 0 error events in 24 hours (newest 2026-12-17), so the quiet proves little. `operations-check` check-ins ok every 10 minutes to 22:20Z.
  - Live, read-only: a made-up `/c/<random>` and its `/photo` answer 404 with `X-Robots-Tag: noindex, noarchive`; blog index and a post load with `application` and `blog` stylesheets; landing and sign-up 200; `/up/ready` ok. A real shared link was not tried (flag off).
  - Flags `catch_share_link` and `offline_catch_queue`: not touched. Undone: nothing.
  - Status: released.
