---
id: S2F-250
title: An angler can open "Your baits", a private page that shows what each bait in their logbook has caught
status: ready_to_release        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-113
branch: card/S2F-250-my-baits-page
depends_on: []          # can start beside PR 512 (S2F-241) and PR 513 (S2F-231)
touches_schema: false
ios: false              # Rails only; the app shows the same page
flag: my_baits
hard_stop: []           # the one new docs/feature_flags.yml entry is off, class ui: inside the NewFlagEntries exemption
overlaps: [S2F-231, S2F-241, S2F-251]   # S2F-231/241: docs/app_map.yml and e2e/journeys.spec.ts only; S2F-251: the my_baits files
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 2, refine: 1 }
risk: auto_merge/medium
pr: 517
---

## Why
Anglers type a bait on their catches, but no page answers "which of my baits catches fish, of
what, and when?" (I-113). What works here lists top baits for one spot and the season page for
one year. January is when anglers sort the tackle box and restock. We have no numbers on how many
anglers fill in a bait, so this is one read-only page behind a flag: no migration, no JavaScript
and no change to the catch form. The judge fixed the scope on 2027-01-01 (work/decisions.md).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. With `my_baits` on, an angler opens `/logbook/baits` and sees "Your baits": one row per bait in their logbook, most catches first. Each row has the number of catches, the number of species with the top 3 and their counts, the biggest fish with its species, and the number of different spots. Private catches count. Another angler's catches never do, also at a co-owned spot.
   Verify: e2e: `e2e/journeys.spec.ts` "my baits: what each bait has caught, from the logbook" · integration: `spec/requests/my_baits_spec.rb` "sums up each bait, private catches included", "never counts another angler's catch at a co-owned spot" · unit: `spec/services/my_baits_spec.rb` "counts catches, species and spots per bait", "lists the top 3 species, ties by name", "orders baits by catches, ties by the folded text"
2. Baits that differ only in capitals or spacing are one row. Any other difference, such as "jig n minnow" and "jig & minnow", is its own row, and the page says so. Catches without a bait are in no row.
   Verify: e2e: the journey in 1 (two casings, one row) · integration: `spec/requests/my_baits_spec.rb` "says baits are grouped as typed" · unit: `spec/services/bait_tally_spec.rb` "folds one bait to its key, nil for a blank" (existing examples unchanged), `spec/services/my_baits_spec.rb` "never joins two spellings", "leaves out catches without a bait"
3. A bait with 3 or more catches shows its best months: at most 2, from the dates on the logbook cards. A bait with 1 or 2 catches claims none, and neither does one whose catches are all in different months. The biggest fish follows the app's one ranking rule and links to that catch. A bait with no measured catch says "No size logged yet".
   Verify: integration: `spec/requests/my_baits_spec.rb` "2 catches show no best months, 3 do", "names the biggest fish and links its catch", "no size logged yet" · unit: `spec/services/my_baits_spec.rb` "best months need 3 catches", "a month with one catch is not a best month", "the best months are the two with the most catches, ties in calendar order", "a catch counts in the month its card shows, in its own zone", "the biggest fish is PersonalBests.best_of over the bait's catches", "no biggest fish without a length or weight"
4. The page gives spots as a number only. It holds no spot name, link, city, state, coordinate, map or time zone.
   Verify: integration: `spec/requests/my_baits_spec.rb` "holds no spot name, place, coordinate or zone" · `spec/routing/location_privacy_sweep_spec.rb` (new `my_baits#show` entry, and "shows no coordinate, place or spot text on the owner's own full baits page")
5. The page shows at most 50 baits. Over that, it says "Showing the 50 baits with the most catches, of 73." It runs the same 2 queries for 5 catches as for hundreds. With no bait logged, the page says where to add one ("Bait / lure" under "Add details" on a catch) and offers "Log a catch". The full page has the same button at the end. An angler whose posting is suspended sees no such button on either.
   Verify: e2e: `e2e/journeys.spec.ts` "my baits: no bait yet, says where to add one" · integration: `spec/requests/my_baits_spec.rb` "51 baits show 50 and say so, 50 say nothing", "without a bait says where to add one", "no log button while posting is suspended" · unit: `spec/services/my_baits_spec.rb` "runs at most 2 queries however many catches and baits"
6. The logbook links to the page, next to the season link, once the angler has a catch. At 390 px wide neither link is cut off, they don't overlap, and the page doesn't scroll sideways. The baits page links back to the logbook. With the flag off the page is a 404 and the logbook has no link to it. Signed out, it asks for sign-in; without agreeing to the terms, it goes to the terms first.
   Verify: e2e: the journey in 1 (follows the link, checks both links at 390 px) · integration: `spec/requests/my_baits_spec.rb` "the logbook links to the page", "links there with season_review off too", "no link on an empty logbook or in a paged frame", "404 and no logbook link with my_baits off", "signed out goes to sign-in", "asks for the terms first" · `spec/routing/ownership_sweep_spec.rb` (new `my_baits#show` rule)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

**Files that stay untouched (PRs 512 and 513 change them)**
- `catches_controller.rb`, `season_review.rb`, `admin_metrics.rb`, `bite_mode_controller.rb`, `season_reviews/show.html.erb`, everything under `app/javascript/`, and `script/bundle_budget.mjs`.

**Route and controller**
- `get 'logbook/baits', to: 'my_baits#show', as: :my_baits`, next to the `logbook/:year` route. That one takes four digits only, so they cannot collide.
- `MyBaitsController#show`: with the flag off, render `errors/not_found` with status 404 and `formats: :html`, as `SeasonReviewsController` does. The app-wide `record_not_found` redirects, so do not use it.
- `authenticate_user!` and `ensure_eula!` stay on. No params are read: everything comes from `current_user`.

**Folding: `app/services/bait_tally.rb`**
- Expose the existing rule once: `BaitTally.fold(bait)` (squish, downcase, nil for a blank) and `BaitTally.label(key)` (first letter capitalised). `BaitTally.top` uses both and keeps its results; its existing examples, and those of `spot_patterns_spec` and `season_review_spec`, stay green unedited.
- No fuzzy matching, no "did you mean", no merge.

**Service: `app/services/my_baits.rb`, `MyBaits.new(user)`**
- Two queries at most: one `pluck` over `user.catches` with a non-null `bait_used` (`id fish_id spot_id bait_used caught_at caught_at_zone length weight`), grouped in Ruby and memoised, as `SpotPatterns` does; one `Fish` query for the names needed by the rows shown. Load no spot.
- `SHOWN = 50`. Order: most catches first, ties by the folded text. Work out species, months and biggest fish for the shown rows only. Also give the total number of baits.
- Species: most catches first, ties by name, top 3; the count is of all of them.
- Best months: `READY_AT = 3` catches for the bait. Month from `CatchTime.local(caught_at, caught_at_zone)`, over all years together. Only months with at least 2 catches count, top 2, ties in calendar order; with none, leave the line out. This is stricter than What works here on purpose: one fish in May is not a pattern.
- Biggest fish: `PersonalBests.best_of(rows)` over the bait's catches, all species together. Do not write a second ranking. Its mixed-measures rule applies as it is: with a weight-only catch in the group, weight ranks.
- Spots: the number of distinct non-null `spot_id`s, deleted or no longer owned spots included, since it is only a count.
- Under-review catches count: it is the angler's own logbook. No cache.

**Page: `app/views/my_baits/show.html.erb`**
- Title and `h1` "Your baits", wrapper `id="my_baits"`. Below it: "Capitals and extra spaces don't matter. Different spellings are listed separately, as you typed them."
- One card with a `ul.m3-species-summary__list`; each bait is an `li.m3-species-summary__row`, whose existing `overflow-wrap: anywhere` keeps one long word inside the card on a phone. The bait in `<strong>`, then `m3-spot-card__meta` lines:
  - "41 catches · 3 spots" (no spots part when none has a spot)
  - "4 species: Walleye (20), Yellow Perch (12), Black Crappie (6)". "Species:" followed by the one name when there is only one.
  - "Best months: Jan, Feb" ("Best month: Jan" for one)
  - "Biggest: Walleye, 24 in · 5.5 lb", leaving out a missing measure, linked to `catch_path`; else "No size logged yet"
- No "PB" chip or "personal best" wording: the biggest fish on a bait may not be the angler's record.
- No bait: "No baits in your logbook yet." and "When you log or edit a catch, open Add details and fill in Bait / lure.", then the button. Keep the button outside `.m3-empty-state`, which enlarges its icon.
- The log button is a plain link to `new_catch_path`, `m3-btn m3-btn--filled`. S2F-251 adds its marker.
- Bait text is the angler's own free text: plain ERB output, never `raw` or `html_safe`.
- `application.css` is at its budget (21.0 of 21.0 kB): existing classes only. Add no SCSS and no script. Use icons already in `app/assets/fonts/material-symbols-icons.txt` (`phishing`, `add_circle`, `arrow_back`).

**Logbook link**
- In `catches/index`, in the same paragraph as the season link and after it, `m3-btn m3-btn--tonal`, icon `phishing`, text "Your baits". Render the paragraph when either link shows.
- The rule goes in `CatchesHelper` (`my_baits_link?(catches)`): flag on, a catch on the page, not a turbo frame request. It runs no query to ask whether any catch has a bait: the page explains itself.

**Flag**
- Add one entry at the end of `docs/feature_flags.yml`: `added`, `summary`, `class: ui`, `code`, `metric`. No other field, and no change to any existing entry, comment or order: anything else is a `gate_integrity` stop.
- `metric` must be final, because editing it later is a stop: "/admin My baits panel (S2F-251): anglers who opened the page, catches logged from its link; required before my_baits goes past admins".
- Every `code` glob must match a file that exists in this PR (`flag_registry_spec`).

**Judge rulings (2027-01-01)**
- Judge: the biggest fish ranks all species on a bait together with `PersonalBests.best_of`, as What works here does: accepted. Known cost: one weight-only catch makes weight rank, so a small weighed fish can beat a long unweighed one. No second rule for it here.
- Judge: best months need 3 catches on the bait and 2 in the month, over all years together: accepted, although What works here asks less.
- Judge: 50 rows with no paging, and the log button on both versions of the page: accepted.
- Judge: the number this should move is weekly active anglers, through catches logged from the page's button; an admin reads it on the S2F-251 panel.

## Out of scope
- Slice 2, "Merge into...": it rewrites the angler's catches in bulk and goes back to the judge as its own idea.
- The admin number and the `from=my_baits` marker: S2F-251.
- Filters, sorting, paging, charts, a page per bait, or a link from the spot panel or the season page.
- Any change to the catch form, its bait suggestions, or the offline queue.

## Notes for the developer
- Files: `config/routes.rb`, the new controller, service and view, `bait_tally.rb`, `catches_helper.rb`, `catches/index.html.erb`, `docs/feature_flags.yml`, `docs/app_map.yml` (feature `catches`: route, code, specs, summary, notes), specs and e2e.
- `docs/app_map.yml` and `e2e/journeys.spec.ts` overlap with PRs 512 and 513. Add this card's text as its own note paragraph and its own `test.describe` block at the end, and expect a catch-up.
- The route sweeps fail for an unlisted GET route: add `my_baits#show` to `location_privacy_sweep_spec.rb`, `native_variant_sweep_spec.rb` and `ownership_sweep_spec.rb`. Give the owner catches with a bait at the private spot, so the full page is what gets searched.
- Add the page to the angler list in `e2e/support/gates.ts` so the accessibility and overflow gates open it. Do not add it to `e2e/pages.spec.ts`: that also runs on production, where the page is a 404 while the flag is off. Run axe on the full page in the journey.
- The `saveCatch` helper in `e2e/journeys.spec.ts` is local to the season review block, which PR 512 edits; do not move it. The journey runs on the real clock, so read the month from the catch card, never assume it, and give one bait's catches one date.
- The flag-off example stubs `FeatureFlag.enabled?`, as `season_reviews_spec.rb` does: an unset flag is on in tests.
- Invariants: spot privacy (a count only; privacy-auditor reads this card), N+1 (prosopite), `ensure_eula!` unchanged. Feed determinism and Skipper caps are not touched.
- Rollout: `my_baits` stays at admins until S2F-251 is released.

## Log
- 2027-01-01 refiner: created
- 2027-01-01 judge: revise (gate 1 round 1): 9 criteria, the cap is 6. Fold 3 with 4, 6 with 7 and 8 with 9, keeping every behaviour, Verify path and test name. Scope and design are accepted; see the `Judge:` lines
- 2027-01-01 refiner: gate 1 fixes: 3+4, 6+7 and 8+9 folded, six criteria; no behaviour, Verify path or test name dropped
- 2027-01-01 judge: approve (gate 1 round 2): six criteria, the three folds keep every behaviour, Verify path and test name; nothing else is open

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/517, head `37aecab9`.
- Quick checks, 2027-01-01: `bin/verify --fast` passed (only the Azurite examples were skipped: no Azurite here), `bin/lint`, `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (53 of 53 lines, 6 of 6 arms), `bin/app-map --check`. The service, request, ownership and location specs also pass with `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end`, `leap-day`.
- `CI gate`: green on `37aecab9` (2027-01-01).
- `bin/e2e` ran here with the installed Chromium (1243, symlinked to the pinned 1260): "my baits" and "season review" journeys 10 of 10, desktop and mobile; `e2e/gates` angler pages (accessibility light and dark, page hygiene) 6 of 6.

Red first (commit `test(S2F-250): failing specs for criteria 1..6`):
- `bin/rspec spec/services/my_baits_spec.rb`: every example, `NameError: uninitialized constant MyBaits`.
- `bin/rspec spec/services/bait_tally_spec.rb`: "folds one bait..." `undefined method 'fold' for module BaitTally`; "labels a key..." `undefined method 'label'`.
- `bin/rspec spec/requests/my_baits_spec.rb`:
  - "sums up each bait", "without a bait says where to add one": `expected 200 but it was :not_found (404)`.
  - "signed out goes to sign-in", "asks for the terms first": `Expected a <3XX: redirect>, but was a <404: Not Found>`.
  - "never counts another angler's...", "says baits are grouped as typed", "shows a bait as the text...", "2 catches show no best months", "names the biggest fish", "no size logged yet", "holds no spot name", "51 baits", "no log button": `undefined method ... for nil` (no `#my_baits` on the 404).
  - "asks for nothing more with more baits": no rows, `got: [0, 0]`.
  - "the logbook links to the page", "links there with season_review off too", "no link on an empty logbook...": no link found (`nil`).
  - "404 and no logbook link with my_baits off": `No route matches [GET] "/logbook/baits"` instead of the app's own 404.
  - "names the form fields as the catch form does" passed from the start: it guards the existing form's wording the empty page quotes.
- `bin/rspec spec/routing`: `undefined local variable or method 'my_baits_path'` in the native, ownership and location sweeps (the new "shows no coordinate, place or spot text on the owner's own full baits page" included); the completeness examples of the native, location, ownership and e2e coverage specs named `my_baits#show` as a route that does not exist.
- `bin/e2e e2e/journeys.spec.ts -g "my baits"`: 4 of 4 failed waiting for `getByRole('link', { name: 'Your baits' })`.

After red, two of my own tests were corrected: the query-growth example expected 9 rows where the helper's two batches make 6, and the ownership example changed form (below).

For the reviewer:
- Deviation: the card asks for a `my_baits#show` rule in `ownership_sweep_spec.rb`. Its completeness example refuses a `rule_for` on a path without an id, so it is a plain `it` with the same key in its name.
- Existing spec edited: `season_reviews_spec.rb`'s `logbook_link` matched any `/logbook/` link and would now find the baits link with the season flag off. Narrowed to `/logbook/2`; no expectation changed. PR 512 edits this file too.
- Seen, not changed (out of scope): a very long one-word bait is cut off on the logbook's catch card at 390 px. It wraps on the new page.

Files: `config/routes.rb`, `app/controllers/my_baits_controller.rb`, `app/services/{my_baits,bait_tally}.rb`, `app/views/my_baits/show.html.erb`, `app/helpers/catches_helper.rb`, `app/views/catches/index.html.erb`, `docs/{app_map,feature_flags}.yml`, `spec/services/{my_baits,bait_tally}_spec.rb`, `spec/requests/{my_baits,season_reviews}_spec.rb`, `spec/routing/{location_privacy,native_variant,ownership}_sweep_spec.rb`, `e2e/{journeys.spec.ts,route_coverage.yml,support/gates.ts}`.

Round 2, 2027-01-01, head `ceb2e691`, on top of the catch-up merge `4e78dfd5` (answers `## Findings after the catch-up`):
1. I-341: fixed. The paragraph in `app/views/catches/index.html.erb` is now `d-flex flex-wrap gap-2`; no new CSS. The first "my baits" journey checks at 360 and 320 px that the two links are at least 4 px apart.
- Red first: `bin/e2e e2e/journeys.spec.ts -g "my baits: what each bait"`, 2 of 2 failed: `the links do not touch at 360 px`, `Expected: >= 4`, `Received: 0`. The test is its own commit, before the fix.
- Green: `bin/e2e` "my baits" and "season review" 10 of 10, desktop and mobile; `bin/verify --fast` (3784 examples, 0 failures, 64 pending); `bin/lint`.
- `CI gate`: not watched on this head; it was pushed just before hand-off.

## Review
Verdict: approve

Round 3, 2027-01-01, `2024b4dc235b02169e399db0682879cbd7584b70..c546a09b15bb0fdccc75ddbf3c1084f4392d0bf5`, full diff read. No blocking findings.
Earlier: round 1, approve, 0 findings, `75c67b40..37aecab9`; round 2, approve, 0 findings, `becd75fa..ceb2e691`.

Conditions: the base `2024b4dc` is PR 512's head, not main (main is `becd75fa`), so this verdict holds only if PR 512 reaches main first, with that content. `CI gate` was not looked at on `c546a09b`; it must be green before merge.

What was checked:
- Same card diff as approved in round 2: every line it adds or removes matches `becd75fa..ceb2e691`, except the shared `routes` line in `docs/app_map.yml`, which now lists `/logbook/catches/new` and `/logbook/baits`. The rest is moved context.
- Merge `c546a09b`: hand edits only in `config/routes.rb` and `docs/app_map.yml`, both sides kept, nothing lost or doubled. S2F-241's comment ("Its Log a catch buttons") still follows the season route.
- Routes, resolved by running them: `/logbook/2026` goes to the season page, `/logbook/catches/new` to `catches#new` with `from: season_review`, `/logbook/baits` to `my_baits#show`. `logbook/:year` takes four digits only, so order does not matter.
- Logbook paragraph: S2F-241 does not touch `catches/index` or `CatchesHelper`; it is as approved.
- `FROM_LINKS`: still `spot_patterns` and `season_review`. The baits page logs through plain `/catches/new`, so its catches are not counted for the season page; its own marker is S2F-251.
- `season_reviews_spec.rb`: the card's `/logbook/2` finder and S2F-241's `year_links` and `log_links` work side by side; no expectation loosened.
- Run by the reviewer on `c546a09b`: the card's specs, season review (marker spec included), spot patterns, catches requests, flag specs and `spec/routing`: 1,449 examples, 0 failures. `bin/app-map --check` ok. Playwright was not run.

Review-only principles: 1 ok, 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 n/a (no form), 6 n/a, 7 n/a, 8 n/a (the migration is S2F-241's), 9 ok (the one guard example that was never red is named in Dev), 10 n/a (own catches only), 11 ok (journeys on desktop and mobile, links checked at 390, 360 and 320 px; no new system spec), 12 ok

## QA
Round 3, 2027-01-01, head `c546a09b` (PR 512's head `2024b4dc` merged in; the card's own code unchanged). No commits pushed.
Earlier: round 1, pass, head `37aecab9`; round 2, pass, head `ceb2e691` (best months across time zones, and the two links at 320, 360 and 390 px, were checked by hand then, not repeated).

| # | Result | Evidence |
| --- | --- | --- |
| 1 | pass | `my_baits_spec` (service, request) and the journey "my baits: what each bait has caught, from the logbook", desktop and mobile |
| 2 | pass | `bait_tally_spec`, `my_baits_spec` (service, request); the same journey (two casings, one row) |
| 3 | pass | `my_baits_spec` (service, request): best months, biggest fish, "no size logged yet" |
| 4 | pass | `my_baits_spec` "holds no spot name, place, coordinate or zone"; `location_privacy_sweep_spec` |
| 5 | pass | `my_baits_spec` (service, request); the journey "my baits: no bait yet, says where to add one" |
| 6 | pass | `my_baits_spec` (link rules, flag-off 404, sign-in, terms), `ownership_sweep_spec`, the journey (links at 390, 360 and 320 px) |

Where S2F-241 and this card meet, in a browser, desktop and mobile, by clicks from the logbook, one angler going season, baits, season, baits:
- Both links show together and open their own page.
- "Log a catch" on the baits page opens `/catches/new` with no marker; both catches were saved with `logged_via` NULL, also straight after a season one.
- "Log a catch" on the season page opens `/logbook/catches/new`; both catches were saved with `logged_via` `season_review`.
- It was a temporary Playwright script, removed afterwards. Screenshots: `/mnt/project-files/my-baits/round3-journeys-{desktop,mobile}.png` (a full-page capture draws the floating "Mark Spot" over the button; the button was clicked normally).

Ran on this head:
- The card's specs, season review, spot patterns, catches requests and `spec/routing`: 1,442 examples, 0 failures.
- The card's and season review specs with `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end` and `leap-day`: 82 examples each, 0 failures.
- `bin/e2e` "my baits" and "season review": 10 of 10, desktop and mobile.
- `bin/verify --fast`, which runs `bin/spec-for --no-system`: 4,231 examples, 0 failures, 64 pending; Vitest 325.
- `CI gate`: green on the head, mutation checks included. No card file is in `config/mutation.yml`.

Verdict: pass

## Visual
Round 3, 2027-01-01, head `c546a09b` against PR 512's head `2024b4dc` (not main; PR 512 ships first). Images are in `/tmp/visual-S2F-250-r3/` (this session only).
Earlier: round 1, pass, `37aecab9` against `75c67b40`; round 2, pass, `ceb2e691` against `becd75fa`: also 390, 360 and 320 px, the page without a bait, `season_review` off and the default page list.

Covered, `season_review` on, desktop (1280) and Pixel 7 (412), an angler with 20 catches: `/catches` light and dark, `/logbook/2026` light, `/logbook/baits` light and dark. Compared with `my_baits` on twice, off once; the base against itself was identical first. No sideways scroll and no page errors on any of them.

| Page | Runs | Class | What |
| --- | --- | --- | --- |
| `/catches`, `my_baits` off | 1 | none | Pixel-identical to the base |
| `/catches`, `my_baits` on | 2 of 2 | intended | Criterion 6: "The logbook links to the page, next to the season link". Only the new button's own box differs, 8 px right of the season button; nothing else moved. `sheet-catches-phone.png`, `sheet-catches-desktop.png`, `results-on1/`, `results-on2/` |
| `/logbook/2026`, `my_baits` off and on | 3 of 3 | none | Pixel-identical; its "Log a catch" still goes to PR 512's `/logbook/catches/new` |
| `/logbook/baits` | 2 | new page | No baseline, judged by eye: matches the season page's cards, type and buttons, readable in dark; a 68-letter bait wraps inside the card on the phone. `sheet-baits-phone.png`, `sheet-baits-desktop.png`, `baits-phone-bottom.png` |

"Mark Spot" lying over a row is the floating button in a full-page capture; the season page shows the same on the base.

Not repeated from round 2, as the card's views are unchanged: the narrower widths, the page without a bait, `season_review` off, the default page list.

Verdict: pass

## Risk
Verdict: auto_merge

Round 3, 2027-01-01, head `c546a09b` (PR 512's head `2024b4dc` merged in) against base `2024b4dc235b02169e399db0682879cbd7584b70`, PR 517. PR 512 ships to main first under S2F-241.
Earlier rounds: round 1, `37aecab9` on `75c67b40`: auto_merge, medium, 53/53, 0 gaps. Round 2, `ceb2e691` on `becd75fa`: auto_merge, medium, 53/53, 0 gaps.

- Script: `bin/risk-score --base 2024b4dc` exit 0, auto_merge. Tier medium, 25 structural points (+5 routes `config/routes.rb`, +20 size: 19 files, 893 lines). JSON: `/home/user/wt/S2F-250/tmp/risk-S2F-250.json`.
- Changed-line coverage: 100% (53/53); medium tier needs 90%.
- Against origin/main `becd75fa` (both cards together): exit 0, auto_merge, tier high, 50 points (schema +15, routes +5, admin +5, size +25: 40 files, 1803 lines), coverage 75/75 (needs 95%), 0 gaps, no hard stop. Nothing appears only there that S2F-241 would need to answer as a hard stop.
- Local: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome for system specs): 7677 examples, 0 failures, 64 pending.
- CI on `c546a09b`: `CI gate` success, no failed check (`RSpec (system)`, `Playwright e2e` and the four mutation jobs success).
- Hard stops: none.
- Gaps: none (0). Nothing to raise: the merge keeps both new `logbook/...` routes, and neither collides with `logbook/:year` (four digits only).

## Privacy
Verdict: pass, 0 findings (0/0/0). privacy-auditor, range 75c67b40..37aecab9, all 19 changed files read, no specs run.
- Coordinates: `MyBaits` plucks no spot field but `spot_id`, which is only counted; the view shows no spot name, place, coordinate or time zone.
- Surfaces: one new route behind sign-in and terms; no sitemap, JSON, stream, push, email or log output; 404 with the flag off.
- Params: none read; catches come only from `current_user.catches`; a co-owner's catches are not counted.
- User data: private and under-review catches reach only their owner; bait text is escaped; nothing new goes to Sentry, analytics or AI.

Round 2, head ceb2e691 on main becd75fa: pass, 0 findings. Same 19 files; only a layout class and a Playwright check are new; PR 513 and PR 488 change nothing here.

Round 3, head c546a09b (card diff 2024b4dc..c546a09b): pass, 0 findings. App and config changes identical to round 2; the two new logbook routes both need sign-in and accepted terms and do not overlap.

## Conflicts
Round 2, 2027-01-01. PR 512's head (S2F-241, `2024b4dc`, which contains main `becd75fa`) merged as `c546a09b15bb0fdccc75ddbf3c1084f4392d0bf5` and pushed. PR 517 may reach main only after PR 512.
Earlier: round 1, `origin/main` `becd75fa` merged as `4e78dfd5`, no conflicts, resolved.

Conflicts, both settled by keeping both sides, S2F-241's entry first:
- `config/routes.rb`: S2F-241 adds `/logbook/catches/new` (`new_season_catch`), the card adds `/logbook/baits` (`my_baits`), on the same lines. Both kept; S2F-241's comment stays right under the season route it refers to.
- `docs/app_map.yml`, feature `catches`: the `routes` line lists both new routes; the summary keeps the card's "Your baits" sentence; the spec list keeps `season_review_marker_qa_spec.rb` and the two `my_baits` specs.

Merged by git, read and compared: `e2e/journeys.spec.ts`, `season_reviews_spec.rb`, `location_privacy_sweep_spec.rb`, `native_variant_sweep_spec.rb`. Nothing lost or doubled. `git diff 2024b4dc HEAD` has the card's 19 files and exactly its old added and removed lines, except the shared `routes` line in the app map, which now holds both routes.

Quick checks on the merge, test DB migrated: both cards' specs, `spot_patterns_spec` and `spec/routing` 1742 examples, 0 failures; `bin/app-map --check` ok; `bin/lint` passed; `bin/verify --fast` passed (4231 examples, 0 failures, 64 pending; Vitest 325); `bin/e2e` "my baits", "season review" and the admin dashboard journey 12 of 12, desktop and mobile. `CI gate` not watched.

Verdict: resolved

Catch-up: not clean (old base `becd75faf9e3623eaf127a1aae477fe7a149c8e4`, old head `ceb2e691b8bff25e86c5e20188f6f02bbf4be7dc`, new main `2024b4dc235b02169e399db0682879cbd7584b70` (PR 512's head, not main yet), new head `c546a09b15bb0fdccc75ddbf3c1084f4392d0bf5`)
- merging the old head with the new main conflicts
- main changed `config/routes.rb`, `e2e/journeys.spec.ts`, `spec/requests/season_reviews_spec.rb`, `spec/routing/location_privacy_sweep_spec.rb` and `spec/routing/native_variant_sweep_spec.rb`, which the card's diff touches
- the card's diff of `config/routes.rb`, `docs/app_map.yml`, `e2e/journeys.spec.ts` and `spec/requests/season_reviews_spec.rb` differs after the catch-up
- (registry `docs/app_map.yml` changed on both sides: allowed)

## Findings after the catch-up
1. I-341 (visual-reviewer): at 360 and 320 px the season and "Your baits" buttons on the logbook wrap onto two lines with no gap, so the pills touch. Add a gap with existing utility classes on that paragraph in `app/views/catches/index.html.erb` (suggested: `d-flex flex-wrap gap-2`, untested); no new CSS. Prove it in the first "my baits" journey: at 360 px the two links do not touch. The full check round reruns anyway, because PR 513 changed `e2e/journeys.spec.ts`.
