---
id: S2F-021
title: Anglers back after 30+ quiet days see a one-time welcome-back card on the feed with crew counts and log-a-catch / save-a-spot buttons (server-rendered, no dismiss yet)
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-008             # the work/ideas.md entry this came from
branch: card/S2F-021-welcome-back-feed-card
depends_on: [S2F-020, S2F-023]
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # web view rendered by the iOS shell too; no Swift
flag: welcome_back      # FEATURE_WELCOME_BACK: Scott sets `admins` for the first deploy, then `on`
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-024]     # hot files: app/controllers/feed_controller.rb, app/views/feed/index.html.erb (serialize with any other card touching them); S2F-024 edits the new partial
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [feed, frontend, spot-privacy, test, check]
attempts: { review: 0, qa: 0, tests: 1, conflicts: 0, refine: 2 }
risk: auto_merge/high
pr: 273
---

## Why
Idea I-008 (Scott, win-back plan, 2026-12-12): a returning angler lands on the ordinary feed and nothing turns the
visit into a catch or a spot. Strategy behaviour 2 is "comes back because the crew did something"; this card
shows them what the crew did while they were away and puts "log a catch" / "save a spot" one tap away. The
number it should move is weekly active anglers, specifically anglers who come back after 30+ quiet days
("Came back" on /admin, S2F-002); the card's own shown/converted counts are S2F-022.

## Acceptance criteria

1. Given an angler eligible per `WelcomeBack#eligible?` (last catch logged 45 days ago, follows anglers who since
   logged 3 public catches and saved 2 public spots), when they open `/feed`, then the top of the feed (below
   the filter, above the composer) shows a card titled "Welcome back!" with the text "While you were away, your
   crew logged 3 catches and saved 2 spots.", a "Log a catch" button linking to the new-catch page and a
   "Save a spot" button linking to the new-spot page. The card contains no coordinates, spot names, catch
   details or other anglers' names: the counts and the two buttons only.
   Verify: spec/requests/feed_welcome_back_spec.rb "shows the welcome-back card with crew counts and both actions to an angler back after 30 quiet days, with no locations or names"
2. When the crew logged nothing in that time, the card still shows, with the text "Your crew has been quiet. Be
   the first to log one." and the same two buttons. Counts use correct singulars ("1 catch", "1 spot").
   Verify: spec/requests/feed_welcome_back_spec.rb "shows the quiet-crew copy and singular counts"
3. The card is shown once per return: the response that shows it records `welcome_back_seen_at`, and reloading
   `/feed` does not show it again, until the angler logs a catch or saves a spot and then goes quiet for another
   30 days.
   Verify: spec/requests/feed_welcome_back_spec.rb "shows the card once per return"
4. Not shown, and `welcome_back_seen_at` not written, for: an angler active in the last 30 days; a filtered view
   (`/feed?type=catches` etc.); an infinite-scroll page request (`page` param, turbo-stream); and anyone while
   `welcome_back` is off for them (stub `FeatureFlag.enabled?(:welcome_back, user)` false), in which case no
   `WelcomeBack` query runs.
   Verify: spec/requests/feed_welcome_back_spec.rb "does not show or record the card for active anglers, filtered views, paged requests or when the flag is off"
5. The feed itself is unchanged by the card: for the same `seed` and `at`, `/feed` returns the same items in the
   same order with the card shown as without it, and the pagination link still carries `seed` and `at`.
   Verify: spec/requests/feed_welcome_back_spec.rb "leaves the composed feed and its seed/anchor pagination untouched"
6. Showing the card adds a fixed number of queries to `/feed` regardless of crew size (prosopite stays clean).
   Verify: spec/requests/feed_welcome_back_spec.rb "adds a constant number of queries for 2 or 20 followed anglers"

## Design decisions

- **Where it runs:** `FeedController#index` only, and only when all hold: `request.format.html?`,
  `params[:page].blank?`, `feed_type == 'all'`, `FeatureFlag.enabled?(:welcome_back, current_user)`. Then build
  `WelcomeBack.new(current_user)`; if `eligible?`, assign `@welcome_back` and call `mark_seen!` in the same
  request. Put this in a private `welcome_back_card` method; `index` stays readable. It must not read or modify
  `feed_seed`, `feed_anchor`, `sources` or `@items`.
- **Marked seen on render.** "Shown once per return" is satisfied by the render itself. No new route, no request
  from the client. Dismissing the card is S2F-024 and stays client-side.
- **View:** new partial `app/views/feed/_welcome_back.html.erb` (local `welcome_back`), rendered in
  `feed/index.html.erb` right after the `m3-feed__filter` block, guarded by `if @welcome_back`. Reuse the
  `m3-next-step` classes from `shared/_next_step.html.erb` (no new SCSS file); icon `waving_hand`.
  Copy is fixed: title "Welcome back!"; body "While you were away, your crew logged {n catch/catches} and saved
  {m spot/spots}." (`pluralize`), or, when both are 0, "Your crew has been quiet. Be the first to log one."
  Buttons: `link_to new_catch_path, class: "m3-btn m3-btn--filled"` "Log a catch" (icon `phishing`) and
  `link_to new_spot_path, class: "m3-btn m3-btn--tonal"` "Save a spot" (icon `add_location_alt`), both with
  `data: { turbo_frame: "_top" }`. Wrapper has `role="status"` and an id `welcome-back-card`. No close button in
  this card.
- The same partial renders in the iOS shell (`:app` variant uses the same feed view); no native work.
- **Flag rollout:** this GET of the core feed page writes a row, so it is a risky first run under the strategy's
  flag rule. The loop does not set the flag: Scott sets `FEATURE_WELCOME_BACK=admins` for the first deploy, and
  switches it to `on` after the release watch is clean. An unset flag is off for everyone in production
  (`lib/feature_flag.rb`), so merging before Scott sets it ships nothing visible; tests default it on. Kill switch:
  `bin/release-watch flag-off welcome_back`.

## Out of scope
- The dismiss (close) button and its Stimulus controller: S2F-024.
- Any admin metric for the card: S2F-022.
- Per-item previews (photos, names, locations) of crew activity; counts only in this slice.
- Showing the card on Discover, profile or any page but the "All" feed.
- Remembering dismissal separately from "seen", or a "don't show again" setting.
- Setting the flag in production (Scott, see rollout above).
- Native Swift changes.

## Notes for the developer
- Files: `app/controllers/feed_controller.rb`, `app/views/feed/index.html.erb`, new
  `app/views/feed/_welcome_back.html.erb`, new `spec/requests/feed_welcome_back_spec.rb`. Add the new files to
  the `feed` feature in `docs/app_map.yml` (`bin/app-map --check`) and add "welcome-back card for anglers back
  after 30 quiet days" to the feed summary.
- Invariants: feed seed/anchor determinism (feed skill: never touch `:seed`/`:at` handling; the existing
  determinism specs in `spec/requests/feed_spec.rb` must stay green unchanged); spot privacy (counts only);
  N+1 (prosopite raises in request specs); `ensure_eula!` is untouched (feed already requires it); Turbo hover
  prefetch stays off (this GET writes a row).
- Feature flags default to on in test; stub `FeatureFlag.enabled?` for the off case.
- `feed_controller.rb` is a hot file: check `work/cards/` for any other in-flight card touching it before starting.

## Log
- 2026-12-12 refiner: created
- 2026-12-12 judge: revise. Fixes:
  1. 9 criteria (cap 6): split. Suggested: server-rendered card (criteria 1-5 and 9, with 6's counts-only check folded into 1's spec) and a follow-up for the dismiss button, the `dismissible` Stimulus controller and the browser spec (7, 8).
  2. Flag rollout: "ships `on`" is not something the loop can do (no agent sets a flag but `off`). It writes a row on GET of the core feed page, a risky first run by the strategy's flag rule, so the design decision must say: Scott sets `FEATURE_WELCOME_BACK=admins` for the first deploy, then `on`.
  3. Update `depends_on` to both S2F-020 halves (eligibility and crew counts) after its split.
- 2026-12-12 refiner: revised per judge fixes 1-3 (dismiss split to S2F-024, counts-only check folded into criterion 1; rollout admins then on, set by Scott; depends_on S2F-020 + S2F-023)
- 2026-12-12 judge: approve (round 2). Split done (6 criteria); rollout admins then on, set by Scott; seed/anchor, spot privacy, N+1 and ensure_eula! named; depends on S2F-020 and S2F-023.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/273 (branch `claude/s2f-021-welcome-back-feed-card`, head cdc5a3b). **Stacked on #268** (S2F-023, branched from its head 92e0e96). Opened against main; merge `origin/main` into it after #268 merges (no rebase). Do not merge before #268.
- bin/verify: not run as one command (cloud session: system specs cannot start Chrome). Each other stage was run by hand on 2026-12-13 and passed: `bin/app-map --check`; `bin/rspec` without `spec/system` (4179 examples, 0 failures); `bin/rubocop` (690 files, no offenses); `bin/lint` (ERB lint, ESLint, tsc, migration guard); `bundle exec brakeman -q`; `yarn test` (292 passed). Also `bin/changed-lines-coverage --only ruby --base origin/main` (24/24 lines, 12/12 arms) and `bin/tests-accompany-code`. The new specs pass with SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. System specs and Playwright: CI gate.
- Files: `app/controllers/concerns/welcome_back_card.rb` (new), `app/controllers/feed_controller.rb`, `app/views/feed/_welcome_back.html.erb` (new), `app/views/feed/index.html.erb`, `app/services/welcome_back.rb`, `app/assets/fonts/material-symbols-icons.txt` + `material-symbols-outlined.woff2`, `docs/app_map.yml`, `spec/requests/feed_welcome_back_spec.rb` (new), `spec/services/welcome_back_spec.rb`.
- Criteria: 1-6 each covered by the example named in its `Verify:` line in `spec/requests/feed_welcome_back_spec.rb`.
- For the reviewer:
  1. **Smoke-test accounts in crew counts (Reviewer/QA note on S2F-023): fixed here.** `WelcomeBack#crew_ids` now starts from `user.following.real`. The feed never shows smoke-account content (FeedSources, the SmokeAccount concern), so counting their catches would make the card claim activity the angler cannot find. The spot count already excluded them through `Spot.publicly_listed`. New example in `spec/services/welcome_back_spec.rb`: "leaves catches by followed smoke-test accounts out of the catch count". The query count is unchanged.
  2. The private `welcome_back_card` method lives in a controller concern (`WelcomeBackCard`, included by FeedController) because FeedController was exactly at the 100-line `Metrics/ClassLength` cap. `index` still assigns `@welcome_back = welcome_back_card` explicitly. To keep the class at 100 lines, `anchor_param` became a one-line endless method (same behaviour; both arms are covered by feed_spec).
  3. The card's `waving_hand` icon was missing from the self-hosted Material Symbols subset (`spec/lib/material_symbols_spec.rb`). `bin/rails fonts:material_symbols` aborts today: Google Fonts now answers with a `/l/font?kit=...` URL tagged `format('woff2')`, and the task's regex expects a URL ending in `.woff2`. I rebuilt the subset with the same two requests and a looser match. The only change to the list is `+waving_hand`. I left the task unchanged because it is out of scope; it is worth a health idea.
  4. The card is marked seen in the controller, before the view renders. This matches the card's design ("in the same request").
  5. No new route, so `e2e/route_coverage.yml` is unchanged. `ensure_eula!` and turbo prefetch are untouched.

## Review
History: round 1 (this one).

Range: `git diff 92e0e96 cdc5a3b` (stacked on #268 / S2F-023 head 92e0e96; merge-base with origin/main 093292e is b0ac961, so the S2F-023 diff was excluded as instructed). CI gate on cdc5a3b: completed/success (gh api check-runs; RSpec system + non-system, Playwright, mutants, rollback safety all green).

Verdict: approve

Findings: none blocking.

Checked:
- Criteria 1-6: each has the named example in `spec/requests/feed_welcome_back_spec.rb`, and each would fail without the change (card presence/copy/buttons asserted; seen_at asserted written and not written; flag-off asserts `WelcomeBack.new` never called; criterion 5 compares item ids and the next-page URL for the same seed/at with and without the card, and asserts `seed`/`at` in it; criterion 6 measures shown-minus-hidden queries at 2 and 20 crew). No spec deleted, skipped or loosened; feed_spec.rb unchanged.
- Controller: `WelcomeBackCard#welcome_back_card` gates on html, no `page`, `feed_type == 'all'`, then the flag, before building `WelcomeBack`; reads no seed/anchor/sources/items. `ensure_eula!`/`authenticate_user!` untouched. `anchor_param` endless-method rewrite is behaviour-identical. Moving the method into a concern for ClassLength is fine and the concern is in the app map.
- `WelcomeBack#crew_ids` → `user.following.real`: in scope (S2F-023 reviewer/QA/privacy notes explicitly handed this decision to S2F-021); only narrows the count; new service example fails without it; query count unchanged.
- View: counts only (spec asserts no coordinates, spot/city/fish/angler names in the card), `pluralize` for singulars, Material `m3-btn` classes, reuses `m3-next-step` (flex-wrap, works at phone width), no new SCSS, no new route, no user text rendered (no XSS surface).
- Font: compared the old and new woff2 with fontTools. Exactly one new codepoint (U+E766) plus one helper glyph, one new GSUB ligature `waving_hand` → uniE766, no glyph removed, every existing `uni*` glyph outline identical, same axes (FILL, opsz) and tables. The list change is only `+waving_hand`; `spec/lib/material_symbols_spec.rb` (used == listed, size < 60 KB) green in CI.
- app_map: new concern and spec listed, summary and notes updated (caller, flag, GET writes a row, smoke accounts excluded).

Optional:
- `spec/requests/feed_welcome_back_spec.rb:270`: the final `get feed_path(seed: 9, at: now.to_i)` asserts nothing; drop it.
- Card front matter `branch:` says `card/S2F-021-welcome-back-feed-card`; the PR branch is `claude/s2f-021-welcome-back-feed-card`.
- `bin/rails fonts:material_symbols` no longer works (Google Fonts now returns a `/l/font?kit=` URL); worth a health idea, as Dev says.
- The system spec for the card at phone width (`across_viewports`) arrives with S2F-024 by the judge's split; that card should cover both viewports.

Review-only principles: 1 ok (counts only, asserted); 2 n/a (signed-in surface; spot count already starts from `Spot.publicly_listed`); 3 n/a (no disables added); 4 n/a (no AzureService); 5 n/a (no form); 6 ok (card never reads or changes seed/anchor; WelcomeBack's clock is not feed recency; pagination threading asserted); 7 n/a; 8 n/a (no migration/backfill); 9 ok (only FeatureFlag stubbed for the off case, not the thing under test; new examples fail without the change); 10 ok (crew excludes blocks either way; counts only public, not-under-review items; no new action on content); 11 ok (reused wrapping `m3-next-step` layout; browser spec is S2F-024's by the card split); 12 ok (commit messages, comments and card carry no personal details).

## QA
History: round 1 (this one), 2026-12-13, PR head cdc5a3b -> 32d5448 (test-only commit pushed by QA).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Card with crew counts, two actions, no locations/names | pass | `feed_welcome_back_spec.rb` "shows the welcome-back card with crew counts..." green. Fails when the links are swapped or the card is moved below the composer. Browser on :3021 (FEATURE_WELCOME_BACK=on, throwaway returner following QA Angler/QA Friend): card below the filter and above the composer, "1 catch ... 1 spot". The buttons go to /catches/new and /spots/new at 1280px and 390px, the waving_hand glyph renders, and there is no horizontal overflow. Screenshots: /tmp/qa021/shots/flag-on-desktop.png, /tmp/qa021/shots/flag-on-mobile.png |
| 2 | Quiet-crew copy; singular counts | pass (spec gap closed) | "shows the quiet-crew copy and singular counts" green. It fails without `pluralize`, but `catches.zero? && spots.zero?` -> `||` **survived**: no example had exactly one zero count. QA added "shows the counts sentence, not the quiet copy, when only one of the counts is zero", which kills `||`, `catches.zero?` alone and `spots.zero?` alone |
| 3 | Shown once per return | pass | "shows the card once per return" green (seen_at written, reload hides it, a catch resets it, the 30-day boundary is checked on both sides). It fails when `mark_seen!` is removed or `eligible?` ignored. Browser: the post-login landing on /feed shows the card and the reload does not |
| 4 | Not shown/recorded: active, filtered, paged, flag off (no WelcomeBack query) | pass (spec gap closed) | "does not show or record the card for active anglers..." green. It fails when the `page`, `feed_type`, flag or `eligible?` guard is removed. Removing `request.format.html?` **survived**: a JSON GET /feed runs the action (406 afterwards) and would write seen_at with nothing shown. QA added "does not record the card as seen for a non-HTML request to the feed", which kills it. Flag off in the browser (server restarted without FEATURE_WELCOME_BACK): no card at either width, seen_at stays nil |
| 5 | Feed unchanged; seed/at pagination intact | pass | "leaves the composed feed and its seed/anchor pagination untouched" green. It compares item ids and the next-page URL (page=2, seed, at) with and without the card. `spec/requests/feed_spec.rb` is unchanged and green |
| 6 | Constant query count for 2 vs 20 crew | pass | "adds a constant number of queries for 2 or 20 followed anglers" green (shown minus hidden, equal and <= 8). Prosopite clean |

Also checked:
- **Unhappy paths.** QA added "shows the card in the iOS shell too, once" (`:app` variant, Turbo Native UA) and "redirects a signed-out visitor without a card". Blocked anglers and smoke-test accounts are left out of the counts (`spec/services/welcome_back_spec.rb`; dropping `.real` fails "leaves catches by followed smoke-test accounts out...").
- **Time.** The card spec (10 examples) and the service spec are green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day; the original 26 examples also pass at 2027-03-01 and 2030-06-15. `bin/flake-detect` runs 3 times, all stable. Every spec freezes the clock with `travel_to`.
- **Gates.** The diff touches no `config/mutation.yml` subject. CI gate, Tests accompany code and changed-lines coverage (inside RSpec) are green on cdc5a3b. `bin/tests-accompany-code` is ok locally.
- **Gate run (cloud session, all `bin/verify` stages but system specs, by hand on 32d5448).**
  - `bin/app-map --check` ok
  - `bin/rspec` over spec/ minus spec/system and spec/agent_loop: 4002 examples, 0 failures, 62 pending
  - `bin/rspec -r rails_helper spec/agent_loop`: 179 examples, 0 failures
  - `bin/rubocop`: 690 files, no offenses
  - `bin/lint`: ok
  - `bundle exec brakeman -q`: 0 warnings
  - `yarn test`: 292 passed
  - `bin/test-hygiene`: clean
  - System specs and Playwright: CI only (green on cdc5a3b, to be re-run on 32d5448).
- **Dev DB.** I added a throwaway user to the dev DB, deleted it, then re-ran `bin/rails db:seed`. QA fixtures were not modified.
- **Not done.** `FEATURE_WELCOME_BACK=admins` was not tried in the browser; `FeatureFlag` covers it in its own unit spec.

Verdict: pass

## Risk

Verdict: more_tests
Head: 32d5448 (stacked on PR 268 / S2F-023 head 92e0e96; scored with `--base 92e0e96` so only this card's diff counts)
Tier: high, 42 structural points (+20 auth: app/controllers/concerns/welcome_back_card.rb; +10 feed: feed_controller.rb, feed/_welcome_back.html.erb, feed/index.html.erb; +12 size: 10 files, 430 lines)
Specs: bin/rspec without system specs (no Chrome in this session): 4183 examples, 0 failures, 62 pending (Azurite, unreachable). `CI gate` on 32d5448: success (covers system specs). `yarn test:coverage`: lines 100%, branches 99.08%.
Changed-line coverage: 100.0% (14/14), tier needs 95%.
Hard stops: none.

Gaps:
1. app/controllers/concerns/welcome_back_card.rb (whole file, new): script rule `missing_spec` wants a unit spec at spec/controllers/concerns/welcome_back_card_spec.rb (host controller double: runs only for html, no page param, type all, flag on; no WelcomeBack query when flag off; marks seen only when eligible). Lines are already covered through spec/requests/feed_welcome_back_spec.rb, so this is a placement gap only.

History: round 1: more_tests/high (first score).

## Visual
History: round 1 (this one), 2026-12-13, origin/main 093292e vs PR head 32d5448.

Setup: own worktree and scratch dev DB (`spot2fish_visual_s2f-021`, seeded on main, `db:migrate` on the branch: nothing pending), port 3121, `playwright.visual.config.ts`. Pages: the default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`) plus `/catches/new` and `/spots/new` (the card's button targets), desktop (1280) and mobile (Pixel 7, 412), 24 shots. The dev-login angler (user 1) was then made eligible in the scratch DB (account and own catches/saves backdated 45-60 days): `WelcomeBack` eligible, crew 2 catches / 18 spots.

| Run | Result |
|---|---|
| Branch, flag unset, angler not eligible, x2 | 24/24 identical to main |
| Branch, flag unset, angler eligible, x2 | 24/24 identical to main; `welcome_back_seen_at` stayed null. So the rebuilt icon font renders every existing icon on these 12 pages unchanged |
| Branch, `FEATURE_WELCOME_BACK=on`, eligible, `/feed` desktop + mobile, x2 (seen_at reset before each) | only difference is the new card, same in both runs |
| Branch, flag on, full default suite once | 23/24 identical; desktop `/feed` shows the card (intended); mobile `/feed`, run next, does not, because desktop had already recorded it as seen (criterion 3) |

Differences:
- `/feed`, desktop and mobile, flag on: **intended** (criterion 1: "below the filter, above the composer ... 'Welcome back!' ... 'Log a catch' ... 'Save a spot'"). The card sits between the filter row and the composer. Everything below it shifts down by the card's height (desktop +75 px, card 1092x75; mobile +107 px, card 380x148). Nothing else changes. There is no horizontal scroll (mobile scrollWidth 412 = viewport). Desktop: icon, title and text on the left, buttons on the right, in one row. Mobile: the buttons wrap under the text and stay inside the card. The `waving_hand`, `phishing` and `add_location_alt` glyphs render as icons, not ligature text. The card uses the same `m3-next-step` container and buttons as the first-create nudge, and the dark text on the teal container is easy to read. Screenshots: /tmp/visual-S2F-021/feed-flag-off-{desktop,mobile}.png (expected), feed-flag-on-{desktop,mobile}.png (actual), feed-diff-{desktop,mobile}.png, card-{desktop,mobile}.png; main baseline /tmp/visual-S2F-021/main-baseline/.
- Noise (harness, not app): (a) the dev login follows its redirect to `/feed`. That request carries `Accept: */*`, so it is not `format.html?`, and the card stays unrecorded until the captured `/feed?seed=..`. For the per-project captures I signed in with `maxRedirects: 0` and then visited `/spots` first. (b) User 1 has not seen the onboarding tour, so the masked Shepherd step and its overlay cover the middle of `/feed` on main and on the branch alike. I marked the tour as seen in the scratch DB to get the clean card shots above. (c) The "Signed in as" snackbar appeared when `/feed` was the first page after the login; it shows on main too.

Observation (not a fix for this card): on the `secondary-container` background, the tonal "Save a spot" button has no visible container, so it reads like a text button. The existing first-create nudge (`shared/_next_step`, its Trophy Case button) looks the same way, and the card's design asks for `m3-btn--tonal`.

Verdict: pass

## Privacy
- 2026-12-13 privacy-auditor at 32d5448 (diff 92e0e96..32d5448): clean; view renders counts only (closes S2F-023 follow-up). 1 LOW, no action: exact counts are safe only because they come from public, unreported, publicly_listed content; keep the spec assertions that pin that scoping.

## Tests
History: round 1 (this one), 2026-12-13, head 32d5448 -> e814617.

- Gap 1 (`missing_spec`, app/controllers/concerns/welcome_back_card.rb): closed. New `spec/controllers/concerns/welcome_back_card_spec.rb` (11 examples, frozen clock via `travel_to`), added to the `feed` feature specs in `docs/app_map.yml`. A plain host class includes the concern and supplies request/params/feed_type/current_user. Covers: eligible fresh HTML "All" load -> returns the viewer's WelcomeBack and writes `welcome_back_seen_at = now`; next load -> nil (once per return); active angler -> nil, nothing written; flag off for the viewer -> nil, `WelcomeBack.new` never called, nothing written; flag off for someone else -> card still shown (flag is checked for `current_user`); JSON, paged, paged turbo-stream and `type=catches` -> nil, WelcomeBack not built, nothing written; blank `page` counts as fresh; method stays private.
- Proven to fail without the change: on origin/main the concern does not exist (spec cannot load). Also mutation-checked against the branch code: each of 10 hand mutants (drop the html? / page / feed_type / flag / eligible? / mark_seen! guard, flag checked for nil, return nil, build WelcomeBack before the flag, make the method public) fails at least one example.
- Note (not a bug): `Mime[:turbo_stream].html?` is true in Rails, so the concern's `html?` guard alone does not block turbo-stream; `page_unless_paging` turns page-less turbo-stream GETs into HTML and paged ones are blocked by the `page` guard. The spec pins the paged turbo-stream case.
- Bugs found: none.
- Runs: new spec green under SPEC_CLOCK unset, utc-midnight, month-end, year-end, leap-day; rubocop clean; `bin/test-hygiene` clean; `bin/app-map --check` ok; non-system suite 4013 examples, 0 failures, 62 pending.
- `bin/risk-score --base 92e0e96`: Risk: auto_merge (tier high, 42 structural points, 11 files, 541 lines), changed-line coverage 100.0% (14/14), no gaps.

## Conflicts
- History: 2026-12-13 caught up with main after S2F-023 (#268, squash f989d76) and S2F-011 (#265, 4a3583a) merged.
- Merge 1 (origin/main f989d76 -> e06a22d), conflicted: `app/services/welcome_back.rb`, `spec/services/welcome_back_spec.rb`, `docs/app_map.yml`. Main wanted S2F-023's squash of the same WelcomeBack service, spec and map entry; this branch wanted S2F-023 plus this card's changes (e.g. `crew_ids` via `following.real`, feed card wiring). Main's welcome_back.rb and its spec were byte-identical to S2F-023's branch head 92e0e96, so the branch side was kept. `docs/app_map.yml` was 3-way merged against 92e0e96: main's S2F-030/S2F-014/S2F-038 entries and notes plus this card's map edits, no hand edits.
- Merge 2 (origin/main 4a3583a, S2F-011 -> 38543a4): no conflicts.
- `git diff origin/main HEAD` equals `git diff 92e0e96 e814617` (apart from index lines).
- Verify (cloud session, by hand): `bin/app-map --check` OK; `bin/rubocop` 700 files, no offenses; `bin/lint` pass (ERB lint, ESLint, tsc, migration guard: no new migrations); non-system rspec 4297 examples, 0 failures, 63 pending. System specs not run locally. `CI gate` on 38543a4: success.
- Catch-up: not clean (merge 1 had conflicts; `docs/app_map.yml` changed on main and is in the card's diff; the card's diff itself is unchanged). Old base 92e0e96 (S2F-023 head; git merge-base with main was b0ac961), old head e814617, new main 4a3583a, new head 38543a4.
- Verdict: resolved
- Merge 3 (origin/main 63b5b60: PR 284 05de6ea + S2F-022 #272 -> 43ef229): no conflicts. Overlap: `docs/app_map.yml` (main added the engagement page's "Welcome-back card" metric note to the admin feature; this branch's map edits are in other features), git auto-merged it, both kept. Main's `AdminMetrics#welcome_back_stats` reads `users.welcome_back_seen_at`, which this branch's `WelcomeBack#mark_seen!` writes: compatible. Verify (cloud session, by hand): `bin/spec-for --no-system` over every file changed by either side: 233 examples, 0 failures (+ vitest 10 passed); `bin/rubocop` on changed .rb: 9 files, no offenses; `bin/app-map --check` OK. Full bin/verify and system specs not run locally; `CI gate` on 43ef229: success.
- Catch-up (merge 3): not clean (`docs/app_map.yml` changed on main and is in the card's diff; no conflicts; card diff `4a3583a..38543a4` equals `63b5b60..43ef229` apart from index lines). Old base 4a3583a, old head 38543a4, new main 63b5b60, new head 43ef229.
- Verdict (merge 3): resolved

## Risk
History: earlier round auto_merge/high at e814617 (base 92e0e96).
Round at 43ef229 (merge of origin/main 63b5b60; base 63b5b60; non-system rspec 4302 examples 0 failures, system specs excluded in this container, CI proves them; yarn test:coverage lines 100%).
- Verdict: auto_merge
- Tier: high; 42 structural points (+20 auth welcome_back_card.rb, +10 feed, +12 size), 11 files, 541 lines
- Changed-line coverage 100.0% (14/14), tier needs 95%
- CI gate on 43ef229: success
- Hard stops: none
- Gaps: 0

## Release
- 2026-12-13 releaser: merged PR 273 as a5d4a7b3feb54557196cf2598acaa573ac9a8b12 (squash, pinned to 43ef229). Release batch A (273 + 276), one release-watcher run after the last merge; rollback target Heroku v146 (63b5b60). Migration: none. Flag: welcome_back, not set by the releaser. Status: deploying.
- 2026-12-13 release-watcher: Heroku v148 (15f0144) released 2026-12-13T21:01:37Z, previous v147 (a5d4a7b); gate run 49163358513 (Post-deploy gate 15f0144) success; Sentry watch healthy (16 checks, 30 min, ended 21:38:06Z); monitor.yml no red run after release. Covers batch A (S2F-021 + S2F-024). Status: released.
