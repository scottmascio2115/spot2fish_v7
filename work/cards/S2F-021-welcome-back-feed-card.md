---
id: S2F-021
title: Anglers back after 30+ quiet days see a one-time welcome-back card on the feed with crew counts and log-a-catch / save-a-spot buttons (server-rendered, no dismiss yet)
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 2 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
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
