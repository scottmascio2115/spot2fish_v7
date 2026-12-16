---
id: S2F-060
title: "What works here" panel on your own spot, from your own catches there
status: released                # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-018
branch: card/S2F-060-spot-patterns-panel
depends_on: []
touches_schema: false
ios: false
flag: spot_patterns
hard_stop: []           # the one new docs/feature_flags.yml entry is off, class ui: inside the NewFlagEntries exemption (script/agent_loop/new_flag_entries.rb)
overlaps: [S2F-039]     # app/views/spots/show.html.erb (S2F-039's Bite mode button in the owner header block)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 1, refine: 0 }
risk: auto_merge/medium
pr: 314
---

## Why
An angler at a spot they have fished 20 times has to scroll the logbook to remember what
worked there: the spot page shows the pin, notes and photos, but nothing from their own
catches (I-018). That is the "remember what worked (where, when, what bait)" job in
work/strategy.md "Who it's for". Catches already carry `spot_id`, `fish_id`, `bait_used`,
`caught_at`, `length` and `weight`, with an index on `spot_id`, so this is read-only, no
migration, no AI, no new host.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. An owner (or co-owner) of a spot who has logged 3 or more catches there sees a "What works here" card on the spot page under the spot card, reading e.g. "Your 14 catches here", "Top species: Largemouth Bass (9), Bluegill (3), Black Crappie (2)", "Top baits: Green pumpkin senko (6), Spinnerbait (4), Nightcrawler (2)", "Best months: May, September", "Personal best here: 22 in Largemouth Bass (May 3, 2026)" and "Last catch 12 days ago".
   Verify: e2e: `e2e/journeys.spec.ts` "spot patterns: log three catches at my spot and see what works here" · integration: `spec/requests/spot_patterns_spec.rb` "shows the panel to an owner with three or more catches at the spot"
2. The numbers come only from the viewer's own catches at that spot (private and public alike): a co-owner's or any other angler's catches at the same spot never count and never show, and a non-owner viewing a shared or public spot sees no panel and no empty state at all.
   Verify: integration: `spec/requests/spot_patterns_spec.rb` "a co-owner sees only their own catches", "another angler's catches at the spot never count" and "a non-owner of a public or shared spot sees no panel" · unit: `spec/services/spot_patterns_spec.rb` "counts only the given user's catches at the given spot"
3. The rules: top species is up to 3 by count, ties by species name; top baits is up to 3 by count after folding case and whitespace ("  Green Pumpkin  Senko" and "green pumpkin senko" are one bait), blank baits ignored, ties by the folded text, shown with the first letter capitalised; best months is up to 2 by count, ties by calendar order; personal best is the longest catch with a length (ties: heavier, then newer), else the heaviest with a weight, else the line is left out; last catch is the newest `caught_at`. Lines with nothing to show (no baits, no measured catch) are left out rather than shown empty.
   Verify: unit: `spec/services/spot_patterns_spec.rb` "orders species by count then name", "folds bait case and whitespace and ignores blanks", "orders months by count then calendar order", "personal best prefers length, then weight, then leaves it out", "last catch is the newest caught_at" and "omits empty lines"
4. An owner with 0, 1 or 2 catches at the spot sees, in the same place, "Log 3 catches here to see your patterns" with how many they have so far ("You've logged 1 here") and a "Log a catch here" button that links to `/catches/new?spot_id=<spot id>`.
   Verify: e2e: same journey (empty state before the third catch) · integration: `spec/requests/spot_patterns_spec.rb` "shows the empty state with the log-a-catch link below three catches"
5. With the `spot_patterns` flag off for the viewer the spot page is exactly as before (no panel, no empty state), and the page keeps its usual guards: signed-out visitors go to sign-in and a user without accepted terms goes to the terms page. The panel adds a fixed number of queries whatever the number of catches (no N+1).
   Verify: integration: `spec/requests/spot_patterns_spec.rb` "hides the panel when spot_patterns is off", "redirects a signed-out visitor to sign in" and "sends a user without terms to the EULA page" · unit: `spec/services/spot_patterns_spec.rb` "uses at most 2 queries for 25 catches across 5 species"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- No controller change and no new route: `SpotsController#show` stays `def show; end`. The panel is a partial `app/views/spots/_patterns.html.erb` rendered from `spots/show.html.erb` right after `render 'spots/spot'`, only when `@spot.owned_by?(current_user) && FeatureFlag.enabled?(:spot_patterns, current_user)`. `ensure_eula!` and `authenticate_user!` stay as inherited; nothing is skipped.
- Rules live in a plain-Ruby service `SpotPatterns.new(user, spot)` (`app/services/spot_patterns.rb`) exposing `count`, `ready?` (count >= 3), `top_species` (`[[name, count], ...]`), `top_baits`, `best_months` (month numbers), `personal_best` (a Catch or nil) and `last_caught_at`. Scope: `user.catches.where(spot_id: spot.id)`, never `spot.catches` or any scope that reaches other users.
- Queries: one `pluck(:id, :fish_id, :bait_used, :caught_at, :length, :weight)` over that scope, aggregated in Ruby, plus one `Fish.where(id: ...).pluck(:id, :name)` for the species names it shows (top 3 and the personal best). The personal best is rendered from the plucked values, not re-loaded. At most 2 queries; the service memoises so the view calls it once per request.
- Bait folding: `bait.to_s.squish.downcase`; blank after folding is ignored; display is the folded text with `upcase_first`.
- Months are read from `caught_at` as stored (the app runs in UTC; month boundaries are close enough). Display uses `Date::MONTHNAMES`.
- Time-of-day bucket ("6 to 8 am") is NOT in this card: the app stores no angler time zone and the form pre-fills `caught_at` in UTC, so any hour bucket would be wrong by several hours for most anglers. See Open questions.
- Personal best line: "Personal best here: <length> in <species> (<date>)" or "<weight> lb" when only a weight; units from `Catch::LENGTH_UNIT` / `Catch::WEIGHT_UNIT`; numbers via `number_with_precision(strip_insignificant_zeros: true, precision: 2)`; date `%b %-d, %Y`. No photo, no link to the catch.
- Last catch: "Last catch <time_ago_in_words> ago", or "Last catch today" when on the current day.
- Markup: a `card mb-2` with header `m3_icon('insights')` "What works here", body as a short `<dl>` (or list) of the lines above; empty state uses the existing `_empty-state.scss` look with an `m3-btn m3-btn--tonal` "Log a catch here" link to `new_catch_path(spot_id: @spot.id)`. Wrapper id `spot_patterns`. No new SCSS file unless a rule is needed (then `components/_spot-patterns.scss`, imported). No coordinates, no map, no other angler's name or avatar.
- Bite-mode catches count like any other catch, including their bait. Until I-027's fix ships, top baits can show a stale bait that bite mode copied; accepted, no filtering on `logged_via`.
- Flag: `FeatureFlag.enabled?(:spot_patterns, current_user)`, starts off in production (`FEATURE_SPOT_PATTERNS` unset; never set it anywhere outside tests in this PR, or the gate exemption no longer applies). New `docs/feature_flags.yml` entry appended after `bite_mode`, nothing else in the file touched:
  ```yaml
    spot_patterns:
      added: "<merge date>"
      summary: What works here panel on an own spot page, from the viewer's own catches there (S2F-060, S2F-061).
      class: ui
      code:
        - app/services/spot_patterns.rb
        - app/views/spots/_patterns.html.erb
        - app/views/spots/show.html.erb
        - app/controllers/catches_controller.rb
      metric: none yet; /admin What works here panel (anglers shown the panel, catches logged from its link) is the I-018 metric card, required before spot_patterns goes past admins
  ```
  (`catches_controller.rb` is listed now because S2F-061 reads the flag there and must not edit this entry.) Only the fields in `NewFlagEntries::FIELDS`; no `stage:` or `killed:`.
- `docs/app_map.yml`: add `app/services/spot_patterns.rb` to the `spots` feature's code, the two new spec files to its specs, and one sentence to its summary ("Owners see a What works here panel from their own catches at the spot.").

- Judge: time-of-day bucket deferred, confirmed. Strategy "Who it's for" wants anglers to remember what worked; a bucket off by several hours (UTC caught_at, no stored time zone) would teach them the wrong thing and costs trust. It is out of this idea until a separate idea stores or derives an angler/spot time zone; no follow-up card from this card.
- Judge: metric. Strategy "Guardrails, Measurable" requires every feature card to name its number and, when no admin metric shows it, to add the smallest one. The number is weekly active anglers (behaviour 1, a catch logged at the spot; already on /admin via AdminMetrics#weekly_active_anglers), but nothing attributes it to this panel. A view counter or a `logged_via`/source value is a second, separate PR (as S2F-040 was for bite mode), so this card ships with `metric: none yet` only on this condition: the admin metric card for I-018 is carded in this same run (not "later"), and `spot_patterns` stays off or at admins until that card is released (same rule the judge used for bite_mode and S2F-040, decisions 2026-12-14). Without it the 4-week kill review would have nothing to read.

## Open questions (answered by the judge in Design decisions)
1. Time-of-day bucket: the card leaves it out because no angler time zone is stored (see Design decisions). Proposed answer: defer to a later idea that records a time zone (or derives one from the spot). Judge to confirm. Answered: deferred (Judge line above).
2. Admin metric: the idea asks for panel views and catches logged from its link; neither can be counted without a new counter or loosening `catch_params` (which never permits `logged_via`). Proposed answer: ship with `metric: none yet` and card the admin count when `spot_patterns` is ready to go past `admins`. Judge to confirm or ask for a metric card now. Answered: card it now, flag held at admins until it ships (Judge line above).

## Out of scope
- Preselecting the spot on the catch form from `?spot_id=` (S2F-061). Until it ships the link lands on the normal empty form.
- Slice 2 conditions (wind, pressure, moon) from I-017: DEFERRED until I-017 ships.
- Time-of-day bucket (open question 1).
- Any view of other anglers' catches at a spot, any change to `SpotsController`, `catch_params`, bite mode or the logbook.
- Admin metric (open question 2). Native iOS work: the page renders in the Hotwire Native shell as-is.

## Notes for the developer
- Files: `app/services/spot_patterns.rb`, `app/views/spots/_patterns.html.erb`, `app/views/spots/show.html.erb`, `docs/feature_flags.yml`, `docs/app_map.yml`, `e2e/journeys.spec.ts`, `spec/services/spot_patterns_spec.rb`, `spec/requests/spot_patterns_spec.rb`.
- Invariants: spot privacy (panel only for owners, own catches only, no coordinates rendered by the partial; `spec/routing/location_privacy_sweep_spec.rb` already covers `spots#show`); N+1 (prosopite raises in test; the service is 2 fixed queries, assert with a query counter in the unit spec); `ensure_eula!` stays on.
- `S2F-039`'s Bite mode link lives in the owner header block of `spots/show.html.erb`; leave it as is and add the panel below `render 'spots/spot'`, not in that block.
- In test an unset flag counts as on; stub `FeatureFlag.enabled?` for the off case. Check how S2F-039's bite-mode journey sees its flag on under `bin/e2e` and do the same.
- Journey: sign in as a QA angler, create (or use) an own spot, log 1 catch from the normal form choosing the spot in the select, open the spot page and see the empty state ("You've logged 1 here"), log 2 more (different baits, one with a length), reload and see the panel lines. Run desktop and Pixel 7 projects.
- Co-owners: `Spot#owned_by?` is true for every `user_spots` owner; each sees only their own catches.
- Judge: the gate exemption for new off flag entries (script/agent_loop/new_flag_entries.rb, Scott's PR 294) must be on main when this PR is scored; if risk-score still reports gate_integrity for the registry entry, stop and send the card to Scott rather than working around it.
- Judge: rollout rule: `spot_patterns` no wider than admins until the I-018 admin metric card is released.

## Log
- 2026-12-16 refiner: created
- 2026-12-16 judge: approve (open questions answered: time-of-day deferred; metric card required this run, flag held at admins until it ships)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk
History: round 1 head 9f21990 auto_merge/medium. Round 2 (this one), head 0ab0920 (catch-up merge of main 64864d2).

Verdict: auto_merge

- Tier medium, 40 structural points: +20 spot_privacy (`app/views/spots/_patterns.html.erb`, `app/views/spots/show.html.erb`), +20 size (8 files, 743 lines). No hard stops.
- Changed-line coverage 100.0% (36/36), tier needs 90%.
- Local `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 4762 examples, 0 failures, 63 pending. System specs rely on CI.
- CI gate on 0ab0920: completed / success.
- `bin/risk-score` exit 0 (auto_merge).
- Sanity check: unchanged from round 1 (owner-only, own catches, no coordinates, flag-gated). No raise. Gaps: 0.
- Rollout reminder: `spot_patterns` stays off or at admins until the I-018 admin metric card is released.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/314 (branch `card/S2F-060-spot-patterns-panel`, assigned to scottmascio2115)
- Quick checks, 2026-12-16, all passed: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/changed-lines-coverage --only ruby` (36/36 lines, 6/6 arms), `spec/agent_loop/flag_registry_spec.rb` + `risk_score_spec.rb`, `spec/lib/material_symbols_spec.rb`, plus `location_privacy_sweep`, `spots_spec` and `bite_mode_spec` (193 examples, 0 failures). The new specs also pass with SPEC_CLOCK set to utc-midnight, month-end, year-end and leap-day (31/31 each). `yarn test` was not needed because nothing under app/javascript changed.
- CI gate: green on head 6e3caeee2eb9912314201f622b838106070d6705 (2026-12-16). The first head (ded6576) was red on `Playwright e2e` only. The new journey's last regex `/Last catch (today|...)/` did not allow for the whitespace between `<dt>` and `<dd>`; it was fixed to `\s+`. Every earlier step of the journey, including the panel lines, had already passed on desktop and mobile.
- Red first (commit 4393144, specs only):
  - `bin/rspec spec/services/spot_patterns_spec.rb` -> `NameError: uninitialized constant SpotPatterns` (whole file, no service yet)
  - `bin/rspec spec/requests/spot_patterns_spec.rb` -> 7 failures, for example `expect(panel).to be_present` (shows the panel...), `expect(panel_text).to include('Log 3 catches here to see your patterns')` (empty state), `include("You've logged 1 here")` (co-owner), `include("You've logged 2 here")` (another angler), `include('Your 3 catches here')` (omits lines), `include('Personal best here: 5.25 lb ...')`, `include('Your 10 catches here')` (flat query count). The flag-off, non-owner, signed-out and EULA examples passed before the code existed. They pin the old behaviour, as intended.
  - e2e journey "spot patterns: log three catches at my spot and see what works here": not run locally (cloud session); the panel did not exist before the code, so the first assertion on `#spot_patterns` could only pass once it did. Green in CI `Playwright e2e` on 6e3caee (journeys-desktop and journeys-mobile).
- bin/e2e: not run locally (cloud session). The journey passes in CI `Playwright e2e` on 6e3caee at both viewports.
- Files: `app/services/spot_patterns.rb` (new), `app/views/spots/_patterns.html.erb` (new), `app/views/spots/show.html.erb`, `docs/feature_flags.yml` (spot_patterns entry appended after bite_mode, added "2026-12-16"), `docs/app_map.yml` (spots: code, specs, summary), `spec/services/spot_patterns_spec.rb` (new), `spec/requests/spot_patterns_spec.rb` (new), `e2e/journeys.spec.ts`.
- For the reviewer:
  1. Icon deviation: the card says `m3_icon('insights')`, but `insights` is not in the font subset, so `spec/lib/material_symbols_spec.rb` fails with it. `bin/rails fonts:material_symbols` cannot add it either: Google now answers with a `fonts.gstatic.com/l/font?kit=...` URL, and `lib/tasks/fonts.rake` only matches URLs ending in `.woff2` ("No WOFF2 in the answer"). I used `phishing`, which is already in the subset. Fixing the rake task is outside this card and would make a good small health idea; after that the icon can become `insights`.
  2. The species-name query fetches every distinct species at the spot, not only the shown ones. Without them, a count tie at the cut-off could not be broken by name (criterion 3). It is still one query, so the 2-query cap holds.
  3. `personal_best` is a read-only `Catch.new(...)` built from the plucked row, so it is never reloaded. Its species name comes from `SpotPatterns#species_name`.
  4. The journey's last-catch check accepts "today", "less than a minute ago" or "1 minute ago", because the form pre-fills caught_at in UTC and a run that crosses UTC midnight would otherwise flake.

## Review
History: round 1 approve on 6e3caee (below); round 2 (this one), re-review after catch-up merge, approve on 0ab0920.

### Round 2 (2026-12-16, catch-up merge)
Diff identity: same. `git diff e8d3fac898b9ca2018a823bf3166408424e515c1 9f21990a75303e3c3d19d93a10da93ab3d5f35d3` equals `git diff 64864d29c5543a1d1918dd207ffec15d6a11389a 0ab092050e7adc9e8c40f5d0c87c2925764ba1b5`, ignoring `index` lines (empty `diff`, 8 files, +743).

Verdict: approve

Findings: none blocking.

Checked:
- Merge 0ab0920 (parents 9f21990, 64864d2): `git diff 9f21990 0ab0920` is exactly main's S2F-044 change (9 files, +146), with nothing else added. `docs/app_map.yml` at 0ab0920 keeps both sides: spots `summary`, `app/services/spot_patterns.rb`, and both spot-patterns specs (lines 76, 87, 111-112), plus main's `spec/services/photo_fixtures_spec.rb` under moderation (line 582). Our hunks are untouched.
- QA commit 9f21990 (not in round 1's range): it only adds the request spec (9 examples in an `edges` block). No existing example is deleted, skipped or loosened. Each example asserts the rendered output (exact-three boundary, co-owner isolation, admin non-owner sees nothing, escaped markup, no coordinates or map, number formatting, previous-day "today", native variant, native EULA redirect). No stub of the thing under test.
- CI gate on 0ab0920: `completed / success` (check-runs API, run 49752089044).

Review-only principles: 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 ok · 11 ok · 12 ok (unchanged from round 1; QA commit and merge add no new surface)

### Round 1

Range reviewed: `git diff e8d3fac898b9ca2018a823bf3166408424e515c1 6e3caeee2eb9912314201f622b838106070d6705` (merge base = origin/main e8d3fac). CI gate: `completed / success` on 6e3caee (check-runs API).

Verdict: approve

Findings: none blocking.

Checked:
- Criteria 1-5 each implemented and each Verify line has a matching example: request spec (panel, co-owner, stranger, non-owner public/shared, flag off, signed-out, EULA, flat query count), unit spec (scope, ordering and tie rules, bait folding, months, personal best fallbacks, last catch, omitted lines, <= 2 queries) and the e2e journey (empty state at 0 and 1, link to `/catches/new?spot_id=`, panel at 3, desktop + mobile projects).
- Test-first: 4393144 adds all three spec files before the code in 1a41bb4; `## Dev` has `Red first:` lines. The spec edits after the red commit are not loosening: 1a41bb4 corrects the flat-query fixture counts (the helper calls `grow` before the first measure, so 5/10 is right), and ded6576 refactors helpers only.
- Scope: only the files the card lists. `SpotsController` untouched, no route, no SCSS, no migration, flag entry matches the card exactly (fields within `NewFlagEntries::FIELDS`, `FEATURE_SPOT_PATTERNS` set nowhere). `docs/app_map.yml` spots code/specs/summary updated as the card says; the partial is covered by `app/views/spots/**`.
- Privacy and scope of data: the service reads only `@user.catches.where(spot_id:)`; partial renders no coordinates, map, or other angler; rendered only when `@spot.owned_by?(current_user)`. Bait text goes through `<%= %>` escaping.
- Queries: one pluck plus one `Fish` pluck, memoised; `personal_best` is a readonly `Catch.new` from the plucked row (no `after_initialize` on `Catch`). `caught_at` is `null: false`, so `.month` / `.to_date` cannot hit nil once `ready?`.
- Icon: `insights` -> `phishing`. Acceptable. Following the card would mean changing the font subset or `lib/tasks/fonts.rake`, which is out of scope, and `spec/lib/material_symbols_spec.rb` would fail without it. `phishing` is already the app's catches icon (nav, catch form, catches empty state, the Bite mode button on this same page), so it fits a panel built from your catches. The empty state copies `catches/_empty_state.html.erb` markup.

Optional:
- Raise a small health idea for `lib/tasks/fonts.rake` not handling the `fonts.gstatic.com/l/font?kit=` answer (it blocks adding any new icon). Swap to `insights` after that if still wanted.
- `app/views/spots/_patterns.html.erb:9` class `m3-spot-patterns` has no rule behind it; `:26` `<dt>Last catch</dt>` has no colon unlike the other terms.
- `e2e/journeys.spec.ts`: the `goto` followed by `reload()` before the three-catch assertions is redundant.

Review-only principles: 1 ok · 2 n/a (owner-only, signed-in surface) · 3 n/a (no disabled checks) · 4 n/a (no AzureService) · 5 n/a (no form) · 6 n/a (no feed code) · 7 n/a (no admin) · 8 n/a (no backfill/migration) · 9 ok (red commit before code; only the flag is stubbed, not the service) · 10 ok (own catches only, no other user's content shown or acted on) · 11 ok (no system spec added; journey runs at desktop and Pixel 7 in CI) · 12 ok

## QA
History: round 1 (this one), 2026-12-16, on 6e3caee; test-only commit pushed, new head 9f21990.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Owner / co-owner with 3+ catches sees "What works here" with all lines | pass | `spec/requests/spot_patterns_spec.rb` "shows the panel to an owner with three or more catches at the spot"; QA added "turns the empty state into the panel at exactly three catches" and "a co-owner with three catches sees a panel of their own, without the other owner's"; e2e journey "spot patterns: log three catches..." green in CI `Playwright e2e` on 6e3caee (desktop + Pixel 7) |
| 2 | Only the viewer's own catches; non-owners see nothing | pass | request "a co-owner sees only their own catches", "another angler's catches at the spot never count", "a non-owner of a public or shared spot sees no panel" (viewer has 3 catches there); unit "counts only the given user's catches at the given spot"; QA added "shows no panel to an admin looking at a spot they do not own", "renders no coordinates in the panel" |
| 3 | Ordering, folding, month, personal-best and omission rules | pass | unit examples named in Verify all present and asserting exact arrays (species name tie at the cut-off, tab/space/case folding, month tie by calendar, PB length > weight > nil with heavier/newer ties, missing weight lighter); QA added "escapes a bait that looks like markup", "formats lengths without trailing zeros and lists a single best month alone", "does not say today for a catch late on the previous day" |
| 4 | Empty state at 0/1/2 with "Log a catch here" -> `/catches/new?spot_id=` | pass | request "shows the empty state with the log-a-catch link below three catches" (0, 1, 2, href, tonal class); journey clicks the link and checks the URL; QA boundary example checks the link is gone at 3 |
| 5 | Flag off = page as before; sign-in and EULA guards; fixed query count | pass | request "hides the panel when spot_patterns is off", "hides the empty state too when spot_patterns is off", "redirects a signed-out visitor to sign in", "sends a user without terms to the EULA page", "keeps the page query count flat..."; unit "uses at most 2 queries for 25 catches across 5 species"; QA added native-variant panel render and native EULA redirect |

Checks run: card specs pass (unit 14, request 21 incl. 9 QA examples) under `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day (all frozen with `travel_to`); `bin/verify --fast` passed; `bin/spec-for --no-system` over the service, partial and show view: 251 examples, 0 failures. System/Playwright not runnable in this cloud session; CI on 6e3caee: `CI gate`, `RSpec` (incl. changed-lines gate), `Tests accompany code`, `Playwright e2e` all success. Mutation: diff touches no `config/mutation.yml` subject. Proved two QA examples bite by mutating the partial locally (not committed): `== Date.current` -> `> 1.day.ago` fails "late on the previous day"; `ready?` -> `count > 3` fails "exactly three". Mental mutation of the service (>= to >, TOP +/-1, tie keys reversed, `weight || 0`, max -> min) is killed by named unit examples.
Not exercised: a live browser run and screenshots (no Chrome here); mobile width is covered only by the CI journey on Pixel 7. Known, accepted deviation from review: icon `phishing` instead of `insights` (font subset).

Verdict: pass

Round 2, 2026-12-16, on 0ab0920 (catch-up merge of main 64864d2; no QA commits this round): card diff unchanged vs 9f21990 except main's own `docs/app_map.yml` line (`spec/services/photo_fixtures_spec.rb`, another feature); no app/spec/e2e file of the card changed. Card specs 40 examples, 0 failures under default, utc-midnight, month-end, year-end, leap-day; `bin/verify --fast` passed (Vitest 55/55); `bin/spec-for --no-system` 2245 examples, 0 failures, 63 pending. `CI gate` on 0ab0920 was still in_progress when checked; the orchestrator must see it green before gate 2 (system/Playwright proof). All five criteria remain pass as in round 1.

Verdict: pass (pending `CI gate` green on 0ab0920)

## Risk
History: round 1 (this one), head 9f21990.

Verdict: auto_merge

- Tier medium, 40 structural points: +20 spot_privacy (`app/views/spots/_patterns.html.erb`, `app/views/spots/show.html.erb`), +20 size (8 files, 743 lines). No hard stops; the new `spot_patterns` entry in `docs/feature_flags.yml` is inside the NewFlagEntries exemption (no gate_integrity finding).
- Changed-line coverage 100.0% (36/36), tier needs 90%.
- Local `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 4754 examples, 0 failures, 63 pending (Azurite not reachable here). System specs rely on CI.
- CI gate on 9f21990: completed / success.
- `bin/risk-score` exit 0 (auto_merge).
- Sanity check: panel owner-only, own catches only, no coordinates rendered, flag-gated, guarded by request specs. No raise.
- Rollout reminder from the card: `spot_patterns` stays off or at admins until the I-018 admin metric card is released.

Gaps: none.

## Visual
History: round 1 pass, main e8d3fac vs branch 9f21990 (below); round 2 (this one) pass, main 64864d2 vs branch 0ab0920 (catch-up merge).

### Round 2 (2026-12-16, catch-up merge)
Setup: scratch dev DB `spot2fish_visual_s2f060_r2` (seeded, then 13 catches inserted for dev-login user "Ruby" at spot 6 before the baseline, so 14 there; spot 7 has 1, spot 9 has 0), FEATURE_SPOT_PATTERNS=on on both servers, main on port 3074 (baseline), branch on 3073 (compare). Chromium 1243 from /opt/pw-browsers, linked under the build name Playwright 1.65.2 expects (1255) through a scratch PLAYWRIGHT_BROWSERS_PATH. Pages: the default list (/, /discover, /feed, /spots, /catches, /trophies, /trips, /profiles, /me/edit, /admin) plus VISUAL_PATHS `/spots/6` (panel), `/spots/7` (empty state, 1 catch) and `/spots/9` (empty state, 0 catches), at desktop and Pixel 7. 26 captures per run.

Comparison run twice. Both runs showed the same 6 diffs (spots 6, 7 and 9 at both viewports), so nothing was flaky. The other 20 pages matched main in both runs, which means main's S2F-044 merge changed nothing visible.

Differences (screenshots in /mnt/project-files/feature-loop-2026-12-16/S2F-060/round2/):
- `/spots/6` desktop + mobile: the new "What works here" card under the spot card shows "Your 14 catches here", top species, folded top baits ("Green pumpkin senko (6), Spinnerbait (4), Nightcrawler (2)"), "May, September", "24 in Largemouth Bass (Apr 28, 2026)" and "8 days ago". The diff image is red only inside the new card, and everything above it is unchanged. **intended**: criterion 1. Files: visualdiff-spots-6-{desktop,mobile}-{expected,actual,diff}.png, branch-spot6-{desktop,mobile}-{panel,scrolled-bottom}.png.
- `/spots/7` and `/spots/9` desktop + mobile: the empty state reads "Log 3 catches here to see your patterns", then "You've logged 1 here" / "You've logged 0 here", with a tonal "Log a catch here" button. **intended**: criterion 4. Files: visualdiff-spots-{7,9}-{desktop,mobile}-*.png, branch-spot{7,9}-{desktop,mobile}-{panel,scrolled-bottom}.png.
- The "Mark Spot" FAB and the mobile bottom nav overlap the panel in the full-page captures. **noise**: both are position: fixed, and a full-page capture paints them where the viewport sat. Scrolled to the bottom (branch-spot7-mobile-scrolled-bottom.png), the button and text sit clear of both. Same as round 1.
- Mobile scrollWidth = innerWidth = 412 on all three pages, so there is no horizontal scroll. Desktop: 1265 within 1280.

The polish notes from round 1 still apply and none of them blocks: the oversized `add_circle` icon in the empty-state button comes from the existing `_empty-state.scss` rule, the `<dl>` uses browser default indents, and the header icon is `phishing`, not `insights`. The branch's view code is unchanged since 9f21990.

Verdict: pass

### Round 1

Setup: scratch dev DB `spot2fish_visual_s2f-060` (seeded, then 13 extra catches added for the dev-login user "Ruby" at spot 6 before the baseline, so 14 there; spot 7 has 1, spot 9 has 0), port 3071, Chromium 158 from /opt/pw-browsers (the repo's Playwright wants build 1255, not installed, so a scratch config pinned `executablePath`). Pages: the default list (/, /discover, /feed, /spots, /catches, /trophies, /trips, /profiles, /me/edit, /admin) plus VISUAL_PATHS `/spots/6` (panel), `/spots/7` (empty state, 1 catch), `/spots/9` (empty state, 0 catches); desktop and Pixel 7. Extra light + dark captures of the three spot pages (full page, panel element, scrolled to the bottom) from a separate script.

Comparison run twice: the same 6 diffs both times (spots 6, 7, 9 at desktop and mobile); the other 20 pages matched main both runs. No flaky diffs.

Differences:
- `/spots/6` desktop + mobile: new "What works here" card under the spot card: "Your 14 catches here", Top species, Top baits (case/space-folded: "Green pumpkin senko (5)"), Best months "May, September", Personal best "24 in Green Sunfish (Dec 8, 2026)", "Last catch 8 days ago". **intended**: criterion 1, "sees a 'What works here' card on the spot page under the spot card". Lines wrap cleanly at 412 px, no horizontal scroll (scrollWidth = innerWidth at both viewports), readable in dark (light text on dark surface, header a step lighter). Screenshots: visualdiff-spots-6-{desktop,mobile}-{expected,actual,diff}.png, branch-spot6-{desktop,mobile}-{light,dark}{,-panel,-scrolled-bottom}.png.
- `/spots/7` and `/spots/9` desktop + mobile: empty state "Log 3 catches here to see your patterns", "You've logged 1 here" / "You've logged 0 here", tonal "Log a catch here" button. **intended**: criterion 4. Screenshots: visualdiff-spots-{7,9}-{desktop,mobile}-*.png, branch-spot{7,9}-*.png.
- "Mark Spot" FAB and the mobile bottom nav cover part of the panel in the full-page and element screenshots. **noise**: both are position: fixed and get painted at viewport position in full-page captures. Scrolled to the bottom (branch-spot{6,7}-mobile-*-scrolled-bottom.png), the panel's last line and the button sit clear above the FAB and nav. The FAB covers only the card's bottom padding, as it does on every page.

Looked at, not breakage (follow-ups, not blocking):
- The empty-state button icon (`add_circle`) is drawn at 3rem in outline grey with display:block, which makes the tonal button about 76 px tall with a large faint plus. The cause is `.m3-empty-state .material-symbols-outlined` in `components/_empty-state.scss`, which also matches icons inside buttons. This was already there: /catches' own empty state "Log Your First Catch" looks the same on main (existing-catches-empty-state-desktop-light.png). The card asks for "the existing `_empty-state.scss` look", so this is not a regression from this card. In dark mode, grey on dark teal has weak contrast, but the icon is aria-hidden and the label is readable. Suggested health idea: scope that rule to `> .material-symbols-outlined` so button icons keep 18-20 px.
- The `<dl>` uses browser defaults (plain `dt`, `dd` indented 40 px), which uses a lot of width on a phone and differs from the Material typescale used elsewhere. `m3-spot-patterns` has no rule behind it, and "Last catch" has no colon (as review noted). Polish, not broken.
- Header icon is `phishing`, not `insights` (accepted deviation, see Review).

Verdict: pass

## Privacy
privacy-auditor, 2026-12-16.
- Round 2, head 0ab0920 vs 64864d2: 0 findings (0 HIGH / 0 MEDIUM / 0 LOW). The merge added nothing; the card diff is the same 8 files.
- Round 1, head 9f21990 vs e8d3fac: 0 findings. No coordinates, map, JSON or data attributes in the panel; no new route or action; panel only when @spot.owned_by?(current_user) and the flag is on; reads current_user.catches only; bait escaped by ERB; no third-party egress. Not privacy: CatchesController#new ignores spot_id until S2F-061 ships.

## Conflicts
History: round 1 (this one), 2026-12-16, merged main 64864d2 (PR 313, S2F-044 photo spec fixtures) into 9f21990.

- Conflicted files: none. Git auto-merged `docs/app_map.yml`, the one file both sides changed. Main added the new `spec/services/photo_fixtures_spec.rb` to its feature's specs. This branch added the spot-patterns service, view and specs. Both sides' entries are kept, and `bin/app-map --check` is OK.
- Quick check, all passed: `bin/rspec spec/requests/spot_patterns_spec.rb spec/services/spot_patterns_spec.rb spec/services/photo_fixtures_spec.rb` (44 examples, 0 failures) and `bin/verify --fast`.
- Merge commit `Merge origin/main into card/S2F-060-spot-patterns-panel` pushed (no rebase, no force-push).

Verdict: resolved

Catch-up: not clean. Old base e8d3fac898b9ca2018a823bf3166408424e515c1, old head 9f21990a75303e3c3d19d93a10da93ab3d5f35d3, new main 64864d29c5543a1d1918dd207ffec15d6a11389a, new head 0ab092050e7adc9e8c40f5d0c87c2925764ba1b5. There were no conflicts, and `git diff <old base> <old head>` equals `git diff <new main> <new head>` apart from `index` lines. But main changed `docs/app_map.yml` since the old base, and that file is in the card's diff, so the second condition fails.

## Release
- 2026-12-16: squash-merged PR 314, merge commit 1d2cec3f99ec5e228f605089783d33ab4bac12be. Previous release: Heroku v187 (64864d2). Flag spot_patterns off. Awaiting release-watcher.
- 2026-12-16 release-watcher: merge sha 1d2cec3f99ec5e228f605089783d33ab4bac12be. Heroku v188 (new, live 2026-12-16T08:36:45Z), previous v187 (64864d2). Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49755104543 success. Sentry watch 30 min, 16 checks: healthy (no regressions). Nothing undone, no fix idea. Status: released.
