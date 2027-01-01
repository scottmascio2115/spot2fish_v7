---
id: S2F-240
title: An angler can open "Your 2026 on the water", a private page that sums up their season from their own logbook
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-037
branch: card/S2F-240-your-season-page
depends_on: []          # does not wait for PR 499; see "Order with PR 499"
touches_schema: false
ios: false              # Rails only; the app shows the same page
flag: season_review
hard_stop: []           # the one new docs/feature_flags.yml entry is off, class ui: inside the NewFlagEntries exemption
overlaps: [S2F-230, S2F-231, S2F-233, S2F-241]   # S2F-230/233 (PR 499): spot_patterns.rb, personal_bests.rb, docs/feature_flags.yml, docs/app_map.yml, e2e/journeys.spec.ts; S2F-231: app_map, journeys; S2F-241: the season files
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/medium
pr: 504
---

## Why
A season of logging ends with nothing to show for it: the logbook is a list, and nobody looks
back at what the year taught them (I-037). Late December and January are when anglers do look
back. This is a creative bet: the market report says logging fades when the effort does not pay
off, and we have no usage numbers. So it is one read-only page behind a flag, with no migration,
no JavaScript and no change to the catch form. The judge fixed the scope on 2026-12-30
(work/decisions.md).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. With `season_review` on, an angler with 3 or more catches in a year opens `/logbook/2026` and sees "Your 2026 on the water": the number of catches; the number of species, each with its catch count and best catch; the catches in each of the 12 months; and their top baits (up to 3). Private catches count. Another angler's catches never do, also at a co-owned spot.
   Verify: e2e: `e2e/journeys.spec.ts` "season review: a year of catches from the logbook" · integration: `spec/requests/season_reviews_spec.rb` "sums up the angler's own year, private catches included" and "never counts another angler's catch at a co-owned spot" · unit: `spec/services/season_review_spec.rb` "counts catches, species, months and baits of the year only", "ranks each species by PersonalBests over that year's catches", "a species without a size has no best", "runs at most 3 queries however many catches"
2. A catch counts in the year and month of the date on its logbook card. A catch dated December 31 is in the old year's December, one dated January 1 is in the new year's January, and the same holds at the end of any month.
   Verify: unit: `spec/services/season_review_spec.rb` "New Year's Eve and New Year's Day fall in the years their cards show", "a month end falls in the month its card shows" · integration: `spec/requests/season_reviews_spec.rb` "agrees with the date on the logbook card at New Year"
3. The page names the spot with the most catches that year and its count, linked to the spot, only while the angler still owns that spot. A spot that was deleted, or that they no longer co-own, is never named. The page holds no city, state, coordinate or map.
   Verify: e2e: the journey in 1 (spot name and count) · integration: `spec/requests/season_reviews_spec.rb` "names no spot the angler does not own any more", "holds no place, coordinate or map" · unit: `spec/services/season_review_spec.rb` "top spot is the owned spot with the most catches", "no top spot with one catch each" · `spec/routing/location_privacy_sweep_spec.rb` (new `season_reviews#show` entry)
4. With 0 to 2 catches in the year, the page shows none of the summary. It says how many were logged ("You logged 2 catches in 2026.") and offers "Log a catch". The full page has the same button under "Missing a fish?". An angler whose posting is suspended sees no such button on either.
   Verify: e2e: `e2e/journeys.spec.ts` "season review: a thin year asks for the next catch" · integration: `spec/requests/season_reviews_spec.rb` "2 catches show the prompt, 3 show the summary", "a year without catches", "no log button while posting is suspended"
5. The logbook has a link to the season page, above the catch list, once the angler has a catch. From March to December it opens this year. In January and February it opens last year if the angler has a catch dated last year, else this year. The season page links back to the logbook and to the other of the two years.
   Verify: e2e: the journey in 1 (follows the link) · integration: `spec/requests/season_reviews_spec.rb` "the logbook links to last year in January and February for an angler with a catch dated last year, to this year from March", "in January an angler with no catch last year gets this year's link", "no link on an empty logbook or in a paged frame", "links to the other year"
6. Only this year and last year exist. Any other year is a 404 page. With the flag off every year is a 404 and the logbook is unchanged. Signed out, it asks for sign-in; without agreeing to the terms, it goes to the terms first.
   Verify: integration: `spec/requests/season_reviews_spec.rb` "404 for the year before last, next year and 0000", "404 and no logbook link with season_review off", "signed out goes to sign-in", "asks for the terms first"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

**Route and controller**
- `get 'logbook/:year', to: 'season_reviews#show', as: :season_review, constraints: { year: /\d{4}/ }`, placed after `resources :catches`. No plain `/logbook`.
- `SeasonReviewsController#show`: flag check, then the year must be `Date.current.year` or the year before. Both refusals render `errors/not_found` with status 404, as `BiteModeController#bite_not_found` does. The app-wide `record_not_found` redirects, so do not use it.
- `authenticate_user!` and `ensure_eula!` stay on. No id in the path, so there is nobody else's page to ask for: everything reads from `current_user`.
- "This year" is the server's UTC year. Accepted: an angler ahead of UTC gets the new year's page a few hours late, and the year before last disappears on New Year's Eve in the Americas.

**Service: `app/services/season_review.rb`, `SeasonReview.new(user, year)`**
- One `pluck` of `user.catches` for the year, then sums in Ruby, memoised, like `SpotPatterns`. At most 3 queries: the catches, the species ranking, the top spot.
- Widen the query by a day on each side of the year, then keep only rows whose day falls in it. Read the day in ONE private method, used for both year and month.
- Species and bests: give `PersonalBests#species_summary` an optional keyword for the catch ids to rank within; without it, it works as today. It already ranks with `PersonalBests.winners` and returns name, count and best. Do not write a second ranking.
- Call `species_summary` directly, not `species_summary_for`: this page does not depend on the `personal_bests` flag. No "PB" chip or "personal best" wording: a season's best may not be the angler's record.
- Species order: most catches first, then name. `READY_AT = 3`.
- Baits: move the folding, counting and capitalising out of `SpotPatterns#top_baits` into `app/services/bait_tally.rb`, `BaitTally.top(baits, limit)`. `SpotPatterns` and `SeasonReview` both call it. The existing `spot_patterns_spec` bait examples stay green unchanged; the new spec `spec/services/bait_tally_spec.rb` covers blanks, case, spacing and ties. No bait logged: leave the bait section out.
- Top spot: among `user.spots` with `deleted_at` nil, the one with the most of this year's catches, ties to the lower spot id. It needs at least 2 catches there; otherwise leave the section out. If the busiest spot is no longer owned, the next owned one is shown.
- Under-review catches count: it is the angler's own logbook. No cache.

**Page: `app/views/season_reviews/show.html.erb`**
- Title and `h1` "Your 2026 on the water". Then cards in this order: catches and species totals, "Your species", "Catches by month", "Top spot", "Top baits", "Missing a fish?".
- The best of a species reads like the logbook's list: length, weight, date, linked to the catch. "No size logged yet" when there is none.
- Months: a plain `<table class="w-100">`, 12 rows, `Jan` as row header, a `<meter>` with class `w-100` (min 0, max the busiest month's count, `aria-hidden="true"`), and the count as text. All 12 months, also zeros. No Chartkick, no script.
- `application.css` is at its budget (21.0 of 21.0 kB): use existing classes only (`card`, `m3-list`, `m3-spot-card__meta`, `m3-btn`, spacing helpers). Do not add SCSS and do not edit `script/bundle_budget.mjs`.
- Use icons already in `app/assets/fonts/material-symbols-icons.txt` (`emoji_events`, `calendar_month`, `phishing`, `location_on`, `add_circle`, `arrow_back`).
- The log button is a plain link to `new_catch_path`. S2F-241 adds its marker.
- The logbook link is a `m3-btn m3-btn--tonal` in `catches/index`, outside the `catches` turbo frame and above "Your species", worded "Your 2026 season". Shown when the flag is on, `@catches.any?` and it is not a turbo frame request.

**Flag**
- Add one entry at the end of `docs/feature_flags.yml`: `added`, `summary`, `class: ui`, `code`, `metric`. No other field (no stage), and no change to any existing entry, comment or order: anything else is a `gate_integrity` stop.
- `metric` must be final, because editing it later is a stop: "/admin Season review panel (S2F-241): anglers who opened the page, catches logged from its link; required before season_review goes past admins".
- Every `code` glob must match a file that exists in this PR (`flag_registry_spec`).

**Order with PR 499 (S2F-230, `local_caught_at`)**
- Rule in either order: the season page uses the same day as the catch card.
- PR 499 merged first (likely): add `caught_at_zone` to the plucked columns and read the day as `CatchTime.local(caught_at, caught_at_zone)`, like `SpotPatterns::Row#local_caught_at`. Add the example "8 pm on New Year's Eve in Chicago is December of the old year" (02:00 UTC on January 1, zone `America/Chicago`) and one for a zone ahead of UTC.
- This card merged first: read the day from `caught_at` (UTC), as the card on `main` does. Then PR 499's catch-up must make the change above, with both examples; its reviewer checks for it. Write that in this PR's body.
- Never show or log the zone: it hints at where the angler is.
- Before opening the PR, check `origin/main` for `app/services/catch_time.rb` to know which case applies.

**Judge rulings (gate 1, 2026-12-30)**
- Judge: link year. In January and February the logbook link opens last year only when the angler has at least one catch dated last year; otherwise it opens this year. March to December: this year. A new angler in January must not land on a page about a year before they joined. Decide "dated last year" with the same day rule as the page (`SeasonReview` for last year has a count above 0), and only ask in January and February.
- Judge: top spot needs at least 2 catches, ties to the lower spot id, the next owned spot when the busiest is no longer owned: accepted.
- Judge: "this year" is the server's UTC year: accepted, with the few hours' difference at New Year.
- Judge: the second log button ("Missing a fish?" on the full page): accepted, the same plain link as on the thin page and hidden while posting is suspended.
- Judge: a year with no catches says "No catches logged in 2026.", not "You logged 0 catches"; one catch says "1 catch".
- Judge: the number this should move is weekly active anglers, through catches logged from the page's button; an admin reads it on the S2F-241 panel.

## Out of scope
- The feed card, the weekly streak, first and last fish, a share card, and a per-day cache (judge, 2026-12-30).
- The admin metric and the `from=season_review` marker: S2F-241.
- Any change to the catch form, `CatchesController#new`/`#create`, or the offline queue.
- Older years, an email or a push about the page.

## Notes for the developer
- Files: `config/routes.rb`, the new controller, service, view and `bait_tally.rb`, `app/services/spot_patterns.rb`, `app/services/personal_bests.rb`, `app/views/catches/index.html.erb`, `docs/feature_flags.yml`, `docs/app_map.yml` (feature `catches`: route, code, specs, summary, notes; `bait_tally.rb` once).
- The route sweeps fail for an unlisted GET route: add `season_reviews#show` to `location_privacy_sweep_spec.rb` and `native_variant_sweep_spec.rb`. Give the sweep's owner 3 catches so the full page is what gets searched.
- Add the page to the angler list in `e2e/support/gates.ts` so the accessibility and overflow gates open it. Do not add it to `e2e/pages.spec.ts`: that also runs on production, where the page is a 404 while the flag is off.
- Freeze time in the Ruby specs. The journeys run on the real clock and must pass in January too: open the season page by the year of the catches they log, and expect the logbook link's year by the rule in criterion 5. A fresh journey angler whose catches are all dated this year gets this year's link in January and February too; last year's link is right only if one of their catches is dated last year. The form may date a catch by the real clock, so around New Year read the year from the date on the catch card, never assume it, and keep one journey's catches in one year.
- `species_summary` takes ids: with none, return no rows without a query.
- Invariants: spot privacy (own spot names only, no place; privacy-auditor reads this card), N+1 (prosopite; load the top spot once), `ensure_eula!` unchanged. Feed determinism and Skipper caps are not touched.
- Rollout: `season_review` stays at admins until S2F-241 is released. If the page cannot reach members by about 2027-01-15, it goes back to the judge.

## Log
- 2026-12-30 refiner: created
- 2026-12-30 judge: revise (gate 1 round 1): criterion 5 and its tests must follow the link-year ruling; the journey note with them. The other four decisions are accepted; see the `Judge:` lines
- 2026-12-30 refiner: gate 1 fixes: criterion 5, its Verify line and the journey note follow the link-year ruling
- 2026-12-30 judge: approve (gate 1 round 2): criterion 5, its Verify line and the journey note follow the link-year ruling; nothing else is open

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/504 (head 7f16de52)

Checks, 2026-12-30:
- `bin/verify --fast`, `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (64 of 64 lines, 18 of 18 arms), `bin/brakeman` (0 warnings) and `bin/test-hygiene` passed on the feature commit. After the last, view-only commit: `bin/lint`, `bin/rubocop`, the season request specs and the season journeys passed again.
- New and swept specs pass with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day (before the view-only commit).
- `bin/e2e`: both season journeys pass on desktop and mobile, with axe and the page-width check on the full and the short page. Accessibility, page hygiene and bundle budget gates ran before the view-only commit.
- Not run here: system specs (no support in this environment).
- `CI gate`: still running at hand-off, not waited for. Known: the mutation workflow fails at its baseline since PR 502 (its sandbox skips `work/`); not from this card.

Red first (before any app code, commit "test(S2F-240): failing specs for criteria 1..6"):
- `bin/rspec spec/services/bait_tally_spec.rb` (whole file): `NameError: uninitialized constant BaitTally`
- `bin/rspec spec/services/season_review_spec.rb` (whole file): `NameError: uninitialized constant SeasonReview`
- `bin/rspec spec/services/personal_bests_spec.rb`, the two `within` examples: failed at `species_summary`, which took no keyword
- `bin/rspec spec/requests/season_reviews_spec.rb`, 19 of 20 failed:
  - "sums up the angler's own year", "a year without catches": `expected 200 but it was :not_found (404)`
  - "signed out goes to sign-in", "asks for the terms first": `Expected response to be a <3XX: redirect>, but was a <404: Not Found>`
  - "404 for the year before last, next year and 0000": `No route matches [GET] "/logbook/2024"`
  - the logbook link examples: the link was `nil`; the other page examples: `#season_review` was `nil`
  - the flag-off example passed from the start: it describes the old behaviour
- `bin/rspec spec/routing`: `undefined method 'season_review_path'` (privacy and native sweeps), `season_reviews#show` listed but not routed (completeness examples)
- `bin/e2e e2e/journeys.spec.ts -g "season review"`, 4 failed: the logbook link and `#season_review` "element(s) not found"
- Added after the code, because the sweep asked for it: the `season_reviews#show` rule in `ownership_sweep_spec.rb` (`No ownership rule ... for: season_reviews#show`)

Files: `season_reviews_controller.rb`, `season_review.rb`, `bait_tally.rb`, `season_reviews/show.html.erb` (new); `personal_bests.rb`, `spot_patterns.rb`, `catches_helper.rb`, `catches/index.html.erb`, `routes.rb`, `feature_flags.yml`, `app_map.yml`, e2e and specs.

For the reviewer:
- PR 499 is still open and `catch_time.rb` is not on `main`, so the day is read in UTC in `SeasonReview#day_of`. The PR body says what the catch-up must change.
- `spec/support/route_coverage.rb` gives `:year` a sample value; the sweeps' `0` does not meet the route constraint.
- The logbook link's rule is in `CatchesHelper#season_link_year`: `CatchesController` is at RuboCop's class length limit.
- The accessibility gate's angler has one catch, so that gate opens the short page; the full page gets axe in the journey.
- The flag's `code` list names `catches_helper.rb` instead of the unchanged `catches_controller.rb`.

## Review
Verdict: approve

Range read: 2df9dcddd50dfb9f1826ed62d15e21f1643e519d..7f16de52592e2c55d109b8875b5ba324e4ef9bd2 (2026-12-30, round 1). `CI gate`: success on 7f16de52.

Findings: none.

Checked closely:
- `spec/support/route_coverage.rb`: no sweep is weakened. Only a segment named `year` changes, from `0` to `2026`, and `/logbook/:year` is the only route with one; an explicit param still wins and no route is excluded. With sign-in and terms skipped on the controller, the safety net's `/logbook/:year` examples failed (3 of 4), so the sample path reaches the action. That stays true once 2026 is no longer an open year: the sweep records that the action ran, not its status.
- `SpotPatterns#top_baits`: `BaitTally.top` is the old chain unchanged (fold, tally, tie order, limit, capitalise). `spot_patterns_spec` is unedited and passes; without the space folding it fails.
- `PersonalBests#species_summary`: with no `within` the scope and the SQL are as before, and `species_summary_for` still calls it that way. With ids, the angler's `user_id` filter stays on, so a stranger's id returns nothing (spec covers it).
- Ran here: the season, bait, personal bests and spot patterns specs with all of `spec/routing`: 1240 examples, 0 failures. In a scratch copy, removing the owned-spot scope, the `deleted_at` filter, the year scope of the bests, or moving the January/February rule each made specs fail.
- Not run here: Playwright and system specs (read, and covered by the green `CI gate`).

Review-only principles: 1 ok · 2 n/a · 3 n/a (no disabled check added) · 4 n/a · 5 n/a (no form) · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a (own catches only) · 11 ok (no system spec; both journeys run on desktop and mobile with the page-width check) · 12 ok

For PR 499: if this merges first, its catch-up must move `SeasonReview#day_of` to `CatchTime.local` with both zone examples, as this PR's body says.

Optional:
- `app/views/season_reviews/show.html.erb`, short page: with posting suspended, the button's `card-body` renders empty. Put the `if can_log` around the div.

## QA
2026-12-30, round 1, head 7f16de52 (`CI gate` green). No commits pushed.

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | The year summed up, own catches only | pass | All named specs exist and pass; journey passes on desktop and phone. By hand: 25 catches, 5 species, months, baits and top spot equal separate SQL on the same data; a co-owner's 6 catches at the top spot do not show |
| 2 | Day of the logbook card decides year and month | pass | Named specs pass, also with `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day. By hand: a catch at 23:20 UTC on Dec 31, 2025 is in 2025's December |
| 3 | Top spot only while owned; no place or map | pass | Named specs and the privacy sweep pass; the spot link opens the spot |
| 4 | Thin year, no catches, posting suspended | pass | Named specs and journey pass. By hand on phone and desktop: "You logged 2 catches in 2026.", "No catches logged in 2026.", no log button in either page's content when suspended |
| 5 | Logbook link and links between years | pass | Named specs pass (January, February, March by clock travel). By hand in December: link, other year, back links, log button |
| 6 | Only two years; flag off; signed out; terms | pass | Named specs pass. By hand: 2024, 2027, 0000 are 404; flag off gives a 404 and no logbook link; signed out goes to sign-in |

Ran: season, bait, personal bests and spot patterns specs with `spec/routing` (1240 examples, 0 failures, real clock and four `SPEC_CLOCK` values); `bin/verify --fast` passed; `bin/spec-for --no-system` over the card's app files and routes (1188 examples, 0 failures); both season journeys; all of `e2e/gates`. System specs not run here (green in CI).

Tests are worth the tick: 12 one-line breaks in a scratch copy (thresholds, January/February rule, open years, owner scope, deleted spot, tie order, suspended button, frame check, flag check) each failed at least one example. No file is in `config/mutation.yml`.

By hand: axe clean in all states; full page also in dark theme; no page overflow at 320, 390 and 1280 px; no script errors. Screenshots: `/mnt/project-files/season-review/page-phone.png`, `page-desktop.png`.

Posting suspended, short page: the empty `card-body` does not look broken. It reads as even padding under the sentence. The reviewer's tidy-up stays optional.

Not blocking:
- A bait typed as one unbroken 78-character word is cut off at the card edge on a phone; its count still shows.
- `e2e/gates/accessibility.spec.ts` "admin pages" (light theme) fails here on `/admin/ai_usage`, `#chart-2`, contrast 2.84. The same failure came twice out of two runs on `origin/main` (2df9dcdd), so it is not from this card; it was green in CI on this head. Cause not looked into.

Extra tests, not committed: `/mnt/project-files/season-review/S2F-240-extra-specs.patch` adds 3 passing examples to `spec/requests/season_reviews_spec.rb`: a spot only shared with the angler is never named, names show as text not markup, and the flag at `admins` opens the page for an admin only. Worth adding, not required.

Verdict: pass

## Visual
2026-12-30, round 1, head 7f16de52 against `origin/main` 2df9dcdd. Images are in `/tmp/visual-S2F-240/` (this session only).

Covered:
- Diff against main, light theme, desktop (1280) and Pixel 7 (412): `/`, `/discover`, `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`. Two runs with `season_review` off, two with it on.
- One more diff run with `personal_bests` and `spot_patterns` also on: `/catches` and a spot page (its bait list now uses `BaitTally`).
- No baseline on main, so judged by eye: `/logbook/2026` full (27 catches, 7 species, long spot and bait names, a species without a size) and `/logbook/2025` with 2 catches and with none. Light and dark, desktop, 412 and 320 px. `/catches` in the same themes and widths, flag off and on. Not every one of these images was opened; all were measured for overflow.

Differences:

| Page | Runs | Class | What |
| --- | --- | --- | --- |
| all pages, flag off | 2 | none | No difference except `/profiles` below; the logbook is unchanged |
| `/catches`, flag on, desktop and mobile | 2 of 2, and the run with the other flags | intended | Criterion 5: "The logbook has a link to the season page, above the catch list". Tonal button; the list moves down 56 px (72 px with "Your species" shown) and is otherwise the same. `results-flag-on/`, `results-other-flags/` |
| `/profiles`, mobile | 3 of 4 (1 of 2 flag off, 2 of 2 flag on) | noise | The anglers come in another order: `AnglerRanker` is seeded by sign-in time and each test signs in again. The same code and flag passed once and failed once, and the card does not touch this page. `results-flag-off/` |
| spot page, `spot_patterns` on | 1 | none | No difference |

New page: no page overflow at any width, long names wrap, buttons keep their Material styling, icons show as icons, text is readable in both themes. The "Mark Spot" button and bottom bar over the list in full-page images are the app's fixed bars, not a fault of this page.

Not blocking:
- "Your species" and "Top baits": `m3-list` has its own border and rounded corners, so inside a `card` there is a faint second outline and small notches under the header. `card-list-outline.png`. The card asks for these classes and forbids new SCSS.

Not captured: posting suspended (QA checked it by hand) and the iOS app variant.

Verdict: pass

## Risk
Verdict: auto_merge

Head 7f16de52, base origin/main 2df9dcdd (2026-12-30, round 1; no earlier rounds).

- Tier: medium, 30 structural points: routes +5 (`config/routes.rb`), size +25 (1072 lines, 22 files).
- Changed-line coverage: 100% (64/64); medium needs 90%. Request spec and UI test present (`spec/requests/season_reviews_spec.rb`, `e2e/journeys.spec.ts`).
- Local: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 7440 examples, 0 failures, 64 pending. System specs cannot run in a cloud session; they are covered by CI.
- `CI gate`: success on 7f16de52 (RSpec system and non-system, Playwright e2e among the green checks).
- Script sanity check: no raise. The new page is signed-in, reads only the viewer's catches, and is in the privacy, ownership and native sweeps. Had it scored as spot privacy (+20, high tier), its requirements (95%, request specs updated in this PR) are also met.
- Gaps: none.
- Hard stops: none.

## Privacy
Verdict: pass (privacy-auditor, 7f16de52 vs origin/main 2df9dcdd, static read). No findings (0 high, 0 medium, 0 low). Sign-in and terms required, no user or record id in the path, every read starts from the signed-in angler; only the top spot's id, name and count are loaded; no coordinates, place, log line, Sentry context, email or JSON.

## Release
- 2026-12-30 releaser: before merge, live is Heroku v333, commit 2df9dcddd50dfb9f1826ed62d15e21f1643e519d (rollback target). Re-checked head 7f16de52: QA pass, risk auto_merge, hard_stops [], Visual pass, Privacy no findings, CI gate success, up to date with main, slot free.
- 2026-12-30 releaser: merged 08:35:15Z, merge commit ad1505a4c116ba3b7b593e4e4484c089c82f1c41; release-watcher next
- 2026-12-30 release-watcher: Status: released. Merge ad1505a4c116ba3b7b593e4e4484c089c82f1c41; Heroku v334 (08:39:01Z), previous v333 (2df9dcdd). `CI gate` on main for this sha: success (08:37:32Z, before the release).
- 2026-12-30 release-watcher: post-deploy gate https://github.com/scottmascio2115/spot2fish_v7/actions/runs/52713651381 success (post-deploy-check HEALTHY, 26 checks, revision ad1505a4; Playwright 81 passed).
- 2026-12-30 release-watcher: Sentry watch, --since 08:39:01Z, all healthy: window 1 9 min, 6 checks (08:49:33Z); window 2 8 min, 5 checks (08:58:14Z); window 3 8 min, 5 checks (09:06:27Z); window 4 5 min, 4 checks (09:12:32Z). Weak evidence: no error events received since 2026-12-17 (I-163). monitor.yml's latest run is before the release (2026-12-29, green).
- 2026-12-30 release-watcher: not checked live: signed out /logbook/2026 going to sign-in. This session's network policy rejects the production host, and the gate does not open that page. Nothing undone; `season_review` not touched.
