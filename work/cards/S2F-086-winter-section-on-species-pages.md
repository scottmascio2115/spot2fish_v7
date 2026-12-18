---
id: S2F-086
title: Species pages for perch, walleye, crappie, bluegill and pike get an "In winter and through the ice" section
status: in_dev
idea: I-052
branch: card/S2F-086-winter-section-on-species-pages
depends_on: []
touches_schema: false
ios: false
flag: winter_species_content
hard_stop: []
overlaps: [S2F-087, S2F-088]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test, spot-privacy, flag-rollout]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
pr: 338
---

## Why
From December to March, northern anglers search for winter perch, walleye and crappie, but our public species pages (`/fish/:slug`) say nothing about cold water or ice. Only Yellow Perch even mentions ice fishing, as one word in its techniques field (`db/data/fish_species.yml`). Idea I-052, Slice 1 (Scott picked it, work/decisions.md 2026-12-17 22:27Z; market evidence in work/market/2026-12-16.md and 2026-12-17.md). These pages already rank for the species, so short, specific cold-water advice there gives a northern angler a reason to land on the page and follow its sign-up call to action.

This card builds the data file, the loader and the section, and writes the copy for the five core ice species. S2F-088 adds the other species to the same file, and S2F-087 adds the line on the best-times page.

## Acceptance criteria
1. A visitor who is not signed in opens `/fish/walleye` with the flag on and sees a section headed "In winter and through the ice", with `id="winter"` so `/fish/walleye#winter` jumps to it. The section shows that species' winter text from `db/data/fish_winter.yml` and, under it, the fixed ice notice (Design decisions).
   Verify: e2e: `e2e/pages.spec.ts` "a species page shows its winter section" · integration: `spec/requests/fish_spec.rb` "shows the winter section with its anchor and the ice notice for a species with winter notes"
2. A species with no entry in `fish_winter.yml` (for example a saltwater fish such as Red Drum) shows no winter section and no ice notice. The rest of the page is unchanged.
   Verify: integration: `spec/requests/fish_spec.rb` "shows no winter section for a species without winter notes"
3. When the flag is off, no visitor sees the section. At the `admins` stage, a signed-in admin sees it and an anonymous visitor does not.
   Verify: integration: `spec/requests/fish_spec.rb` "hides the winter section when winter_species_content is off" and "shows the winter section only to admins at the admins stage"
4. Turning the flag on for everyone, or editing a species' winter text, changes the page's ETag, so a conditional GET that sent the old ETag gets a fresh 200 with the section, not a 304.
   Verify: integration: `spec/requests/public_pages_http_cache_spec.rb` "a species page revalidates to a fresh 200 when its winter section appears or changes"
5. `db/data/fish_winter.yml` has exactly one entry for each of Yellow Perch, Walleye, Black Crappie, Bluegill and Northern Pike. Every entry's `name` exactly matches a species in `db/data/fish_species.yml`, `setting` is `ice` or `cold_water`, `text` has 3 or 4 sentences and 200 to 700 characters, and `sources` lists at least one `https` URL on a host ending in `.gov`, `.edu` or `.us`. Names are unique. (The expected-name list in the spec grows as S2F-088 adds species.)
   `WinterSpeciesNotes.for(fish)` returns the entry for a catalog fish (name, setting, text) and `nil` for a fish without one. The file is read once per process, and rendering the section adds no database query.
   Verify: unit: `spec/services/winter_species_notes_spec.rb` "every entry names a catalog species, has 3 or 4 sentences, a valid setting and an agency or university source", "covers exactly the expected species" and "returns the note for a species with an entry and nil otherwise" · integration: the `fish_spec.rb` examples in 1 to 3 run under prosopite (no `allow_n_plus_one`)
6. No entry's text makes an ice-safety claim. The spec fails if any text contains `safe`, `safety`, `thick` or `thickness` (any case, whole word or word stem), or a number followed by an inch unit (`inch`, `inches`, `in.`, `"`).
   Verify: unit: `spec/services/winter_species_notes_spec.rb` "no winter text makes an ice-safety or thickness claim"

## Design decisions
- **Data file:** `db/data/fish_winter.yml`, committed and hand-written. It is a list of entries: `name` (exactly as in `fish_species.yml`), `setting` (`ice` or `cold_water`), `text` (3 or 4 plain sentences), `sources` (list of URLs). No migration and no new column. The `fishes` table is not touched. The file is not loaded by `db/seeds.rb` or `rake catches:seed_fishes`.
- **Loader:** `app/services/winter_species_notes.rb`, module `WinterSpeciesNotes`, with `.for(fish)` (looks up by `fish.name`), `.all` and `.names`. It reads the file with `YAML.safe_load_file` once per process, memoizes it frozen, and uses `fetch` on required keys so a malformed file fails loudly in specs. `sources` is not exposed to views.
- **Section:** a partial `app/views/fish/_winter.html.erb`, rendered in `fish/show.html.erb` after the facts `dl` and before "Where to catch". Markup: `<section id="winter">` with an `h2` and the text in a `<p>`. The heading for `setting: ice` is "In winter and through the ice". The heading for `setting: cold_water` (used by S2F-088's bass and catfish) is "In winter and cold water". Put both in a `FishHelper` method so the heading is defined in one place. Reuse existing public-page classes (`m3-public-*`); add SCSS only if nothing fits.
- **Ice notice (fixed text, in the partial, not in the YAML):** "Spot2Fish does not report or judge ice conditions. Before you go out on any ice, check current conditions and guidance from your state's fish and wildlife agency and local officials." It shows under every winter section, both settings. Do not add agency links: I-030 (official rules links) has not shipped. When it does, the notice can link to it in a later card.
- **No structured data change:** the winter text does not go into the FAQPage JSON-LD or the meta description. The `/ice-fishing` hub (Slice 2) will carry FAQPage data.
- **Year-round:** the section is not date-gated. It is written as cold-water and ice advice that stays true all year.
- **Flag:** `FeatureFlag.enabled?(:winter_species_content, current_user)`, exposed to views as a `BasePublicController` private `helper_method` named `winter_species_content?`. Register the flag in `docs/feature_flags.yml` with class `ui`, `added` set to the ship date, and code globs for every file the flag guards across all of I-052 Slice 1, including S2F-087's files that this card does not edit: `app/services/winter_species_notes.rb`, `db/data/fish_winter.yml`, `app/views/fish/_winter.html.erb`, `app/views/fish/show.html.erb`, `app/controllers/fish_controller.rb`, `app/controllers/base_public_controller.rb`, `app/helpers/fish_helper.rb`, `app/controllers/marketing_controller.rb`, `app/views/marketing/best_times_to_fish.html.erb`. The list is complete now because a later edit to an existing registry entry falls outside the new-entry exemption and would be `gate_integrity` work; S2F-087 and S2F-088 do not touch this entry. Metric "none yet; weekly signups on /admin". The summary must say that anonymous visitors (most readers of these pages) see it only at `on`, because `admins` and `pct:25` reach signed-in members only.
- **Caching:** `FishController#show` adds `[winter_species_content?, note&.text]` to its `cache_listing(...)` arguments, so the ETag changes with flag visibility and with the copy. Signed-in responses are already `private` there, so an admin's flagged view is never shared-cached.
- **Copy (who writes it, how):** the developer writes the five entries by hand from sources they have read: state fish and wildlife agency pages (for example Minnesota, Wisconsin, Michigan or New York DNR/DEC pages) and university extension or Sea Grant pages. Each entry covers where the species holds in cold water and under the ice, how early ice differs from late ice, and common baits or presentations. It must be specific to the species (depths, cover, time of day, bait sizes in words), not a generic gear list. Cite the pages read in `sources`. Do not use fishing apps, fishing media or `work/market/` pages as sources or wording. Do not draft through Skipper or any AI call from the app. If a reviewer cannot match a sentence to its sources, the sentence is rewritten or removed. The copy makes no ice-safety claims: no "safe", no thickness numbers, no "when the ice is ready". The ice notice is the only thing the page says about ice conditions.

- Judge: metric. The number is weekly signups on /admin (strategy second number). The app has no signup-source capture yet (no `signup_source`/`ref` handling in app/), so this content-only page change cannot be attributed on its own; because anonymous readers see it only at `on`, the flag may go to `on` without a card-specific metric (unlike S2F-060, a member feature). The `?ref=` capture belongs to Slice 2 or a separate growth-measurement idea.

## Out of scope
- Pumpkinseed, the trouts, the basses and channel catfish (S2F-088).
- The best-times page line (S2F-087).
- The `/ice-fishing` hub, its sitemap entry, FAQPage data and the `?ref=ice_fishing` sign-up path (Slice 2, DEFERRED: a later idea and card once Slice 1 is at `on`).
- Per-state agency links (I-030).
- Showing `sources` on the page.
- Running `/seo-refresh` over the copy (Scott-run, optional, after this ships).
- Any schema change, any change to `fishes`, any iOS change.

## Notes for the developer
- Feature: `public_seo` in `docs/app_map.yml`. Add `app/services/winter_species_notes.rb` and `db/data/fish_winter.yml` to its `code`, add `spec/services/winter_species_notes_spec.rb` to its `specs`, and mention the winter section in its `summary`. `bin/app-map --check` must pass.
- Files: `app/controllers/fish_controller.rb`, `app/controllers/base_public_controller.rb` (helper), `app/helpers/fish_helper.rb`, `app/views/fish/show.html.erb`, new `app/views/fish/_winter.html.erb`, `docs/feature_flags.yml`.
- Flag in tests: in the test env an unset flag counts as on. Stub `FeatureFlag.enabled?` for the off case, or set `FEATURE_WINTER_SPECIES_CONTENT=admins` in the env for the admins case, following the existing flag specs.
- e2e: `pages.spec.ts` also runs against production after each deploy, where the flag is off for anonymous visitors until rollout. Follow the `bootedLocally` pattern in `e2e/features.spec.ts`. When booted locally (CI), the heading and the notice must be visible. When deployed and the section is absent, `test.skip` with a `test-off: flag off in this environment | tracking: never skipped in the CI e2e job` comment (`script/test_reliability/hygiene.rb` format). The e2e DB is seeded from `fish_species.yml`, so `/fish/walleye` exists.
- Flag registry: `spec/agent_loop/flag_registry_spec.rb` (existing) must stay green with the new `winter_species_content` entry in `docs/feature_flags.yml`.
- `template_digests_spec.rb`: keep comments in the new partial free of the word "render" followed by a name. See that spec's header.
- Invariants: spot privacy (the section prints no spot, coordinate or user data, and the spots query is untouched), N+1 (no new queries; the loader is file-only), `ensure_eula!` (public controllers already skip it; no change). No Skipper or Azure use.
- `docs/feature_flags.yml` and `docs/app_map.yml` are also edited by the parallel I-050, I-051 and I-053 cards (S2F-080 to S2F-085, S2F-089 to S2F-092). Expect simple catch-up merges.

## Log
- 2026-12-17 refiner: created from I-052 Slice 1 (Scott's pick, work/decisions.md 2026-12-17 22:27Z)
- 2026-12-17 judge: revise (gate 1 round 1): 1) 8 criteria, cap 6: move 8 (flag registry spec, existing) to Notes and fold 7 (WinterSpeciesNotes.for returns entry/nil, file-only, no query) into 5's unit spec; 2) the new winter_species_content registry entry must already list every file the flag guards across I-052 Slice 1, including S2F-087's app/controllers/marketing_controller.rb and app/views/marketing/best_times_to_fish.html.erb (plus fish_controller.rb, base_public_controller.rb, fish_helper.rb), because a later edit to an existing entry is outside the NewFlagEntries exemption (gate_integrity); metric answered in Design decisions
- 2026-12-17 refiner: applied gate 1 fixes: 6 criteria (old 7 folded into 5, old 8 moved to Notes); Flag design decision now lists all nine Slice 1 files in the registry entry, including S2F-087's marketing controller and best-times view
- 2026-12-17 judge: approve (gate 1 round 2): round-1 fixes 1-2 applied

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/338 (branch `card/S2F-086-winter-section-on-species-pages`, head b9c0ea6). Title no longer says "blocked on copy"; body lists each criterion with its tests.
- Copy (the earlier blocker, resolved): the seo-writer wrote the five entries in `db/data/fish_winter.yml` from Minnesota DNR, Wisconsin DNR and New York DEC pages, listed in each entry's `sources`; committed in b9c0ea6. Checked against the card's rules: one entry each for Yellow Perch, Walleye, Black Crappie, Bluegill, Northern Pike, names match `fish_species.yml`; `setting: ice`; 3 or 4 sentences (Yellow Perch 3, the others 4), 529 to 607 characters; every source an https `.gov` host; no `safe`/`safety`/`thick`/`thickness` stem and no number followed by an inch unit. **Early versus late ice is only in Northern Pike**, because only that species' source covered it; the other four entries cover where the fish holds, time of day and baits but not early vs late ice (a partial miss of the copy design decision; the reviewer may want to accept it or ask for more sources). This session could not open the source pages (proxy refuses those hosts), so sentence-to-source matching is the seo-writer's, not re-checked here.
- Quick checks (2026-12-17, on b9c0ea6): `bin/verify --fast` 2217 examples, 0 failures (63 pending, Azurite-only locally); `bin/lint` pass; `bin/app-map --check` OK; `bin/tests-accompany-code --base origin/main` ok. Branch already contains `origin/main`. No `app/javascript/` change.
- Card specs (`winter_species_notes_spec.rb`, `fish_spec.rb`, `public_pages_http_cache_spec.rb`, `fish_helper_spec.rb`, `flag_registry_spec.rb`): 97 examples, 0 failures under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.
- bin/e2e: `bin/e2e e2e/pages.spec.ts -g "species page"` 4 passed, including "a species page shows its winter section" (local run needs `PLAYWRIGHT_BROWSERS_PATH` at a /tmp alias of the installed headless shell; CI unaffected).
- CI gate on b9c0ea6: **green** (the two copy-dependent reds on f3541a7 are gone).
- Red first:
  - `bin/rspec spec/services/winter_species_notes_spec.rb` -> `NameError: uninitialized constant WinterSpeciesNotes` (before the loader); after the loader with no copy, `covers exactly the expected species` -> `expected collection contained: ["Black Crappie", "Bluegill", "Northern Pike", "Walleye", "Yellow Perch"]` (green since b9c0ea6)
  - `bin/rspec spec/requests/fish_spec.rb -e winter` -> NameError before the loader; with the loader only: "shows the winter section with its anchor..." and "...only to admins at the admins stage" -> `Failure/Error: expect(winter_section).to be_present`
  - `bin/rspec spec/requests/public_pages_http_cache_spec.rb -e winter` -> `Failure/Error: expect(response).to have_http_status(:ok)` (304: ETag did not move)
  - `bin/e2e e2e/pages.spec.ts -g "a species page shows its winter section"` -> first `/fish/walleye Expected: 200 Received: 404` (CI seed had no Walleye; fixed in `e2e/ci_seed.rb`), then `the flag is on in the CI e2e job: no winter section is a failure there` (green since b9c0ea6)
  - `spec/helpers/fish_helper_spec.rb` (both headings) was written with the helper, not before it.
- Files: `app/services/winter_species_notes.rb` (new), `db/data/fish_winter.yml` (new, five entries), `app/views/fish/_winter.html.erb` (new), `app/views/fish/show.html.erb`, `app/controllers/fish_controller.rb`, `app/controllers/base_public_controller.rb`, `app/helpers/fish_helper.rb`, `docs/feature_flags.yml`, `docs/app_map.yml`, `e2e/ci_seed.rb`, `e2e/pages.spec.ts`, `spec/services/winter_species_notes_spec.rb` (new), `spec/helpers/fish_helper_spec.rb` (new), `spec/requests/fish_spec.rb`, `spec/requests/public_pages_http_cache_spec.rb`.
- For the reviewer: (1) the card's note "the e2e DB is seeded from fish_species.yml" is wrong: `bin/e2e` and the CI job run only `e2e/ci_seed.rb`, so I seed Walleye there. (2) `FishController#show` always loads the note (file-only, no query) and the view gates on `winter_species_content?`; the ETag carries `[winter_species_content?, note&.text]` as the card says. With the flag gating in the controller instead, `bin/changed-lines-coverage` flags the `helper_method` line as never called. (3) Request specs give the loader fixture notes (stubbing `YAML.safe_load_file` for `WinterSpeciesNotes::PATH` + `reset!`), so they don't depend on the copy. (4) The section uses the existing `m3-public-nearby` class; no new SCSS. (5) No spot, coordinate or user data in the section; spots query untouched. (6) Early vs late ice only in Northern Pike (see Copy above).

## Review
History: round 1 (2026-12-17, head b9c0ea6): changes, 1 finding (copy).

Verdict: changes

Reviewed `git diff 8c65c2d (origin/main = merge-base) b9c0ea6` in full, 15 files. `CI gate` on b9c0ea6: completed / success. Idea I-052 is `Source: market`: no outbound host, no copied app text, sources are state agency `.gov` pages only.

Findings:
1. `db/data/fish_winter.yml:19-75` (Yellow Perch, Walleye, Black Crappie, Bluegill): the card's copy design decision says "Each entry covers where the species holds in cold water and under the ice, **how early ice differs from late ice**, and common baits or presentations." Only Northern Pike (`:77-89`, "Early in the season weeds still fill much of the water...") does. Black Crappie's "They tend to move deeper once ice forms" touches early ice but gives no contrast with late ice; the other three say nothing about it. "Only the three sources we read covered it for pike" does not narrow the card: the card lists more allowed sources (Michigan DNR, other state agencies, university extension and Sea Grant pages), and dropping a content requirement is a product decision, not one the developer or seo-writer can make. Early vs late ice is also the single most season-specific thing a winter angler searches for, which is the reason the card exists. Done looks like either (a) each of the four entries gains early-vs-late-ice content taken from a cited agency/extension page added to its `sources`, still 3 or 4 sentences and 200 to 700 characters (Walleye is already 4 sentences and near the limit, so it needs rewording, not an added sentence), with `winter_species_notes_spec.rb` green; or (b) the refiner amends the card's copy design decision (with a judge approve logged) to make early vs late ice required only where a cited source covers it, and the card log records that. Code needs no change in either case.

Not verified (not blocking, for whoever reworks the copy or for QA): this review session could not open any source host (dnr.state.mn.us, dnr.wisconsin.gov, extapps.dec.ny.gov are refused by the proxy), and neither could the developer, so no one in the loop past the seo-writer has matched sentences to sources as the card asks ("If a reviewer cannot match a sentence to its sources, the sentence is rewritten or removed"). When the copy is reworked, a short per-entry sentence-to-source note in `## Dev` (which page each fact came from) would let the next reviewer check it, and Scott or a session that allows those hosts should spot-check before the flag goes to `on`.

Code (everything except the copy) is ready: criteria 1 to 6 are implemented and tested. 1: `fish_spec.rb` checks the `section#winter`, its `h2`, the text, the exact notice, no sources and no JSON-LD leak; the e2e test checks heading, notice and `#winter` in viewport with the `bootedLocally` skip pattern and a hygiene-format `test-off` comment. 2: the Red Drum example. 3: flag off (stubbed), and `admins` stage for anonymous, member and admin. 4: the ETag moves flag off->on, stays 304 when unchanged, and moves on a copy edit (`fish_controller.rb:17-20`; signed-in stays `private`). 5: file shape, exact species, `.for`/`nil`, read once, no query; request specs run under prosopite with no opt-out. 6: the forbidden regex, plus an example that pins what it catches. The loader uses `safe_load_file`, `fetch` and frozen `Data` notes and exposes no `sources`. ERB escapes the text. The partial has no spot, coordinate or user data and the spots query is untouched. `docs/feature_flags.yml` lists all nine Slice 1 globs, the anonymous-only-at-`on` summary and the card's metric. `docs/app_map.yml` `public_seo` lists the new code, specs and summary. Test-first: 7c6878b (failing specs) and c68cb4e (e2e seed) come before a938734 and 5e9b0c3. The `e2e/ci_seed.rb` Walleye row is in scope (the card's note about the e2e seed was wrong).

Optional:
- `spec/helpers/fish_helper_spec.rb` came in the same commit as `FishHelper#winter_heading` (5e9b0c3), not before it, as `## Dev` says. The ice heading was red first through `fish_spec.rb`; the `cold_water` heading was not. No action is needed now, since S2F-088's request spec for a `cold_water` species will cover it end to end.
- `e2e/pages.spec.ts:122`: the test could also assert that the section has a non-empty species paragraph, so a blank `text` would fail in the browser and not only in the unit spec.
- `app/services/winter_species_notes.rb:31`: memoization is not synchronized. Two threads racing on first load both parse the same file and the result is the same, so this is harmless. Mentioned only for completeness.

Review-only principles: 1 ok (region-free text; no coordinates, URLs or distances) · 2 n/a (no spot query added; the spots query is unchanged) · 3 n/a (no disabled checks) · 4 n/a (no AzureService) · 5 n/a (no form) · 6 n/a (no feed code) · 7 n/a (no admin aggregation) · 8 n/a (no backfill or migration) · 9 ok (request specs fix the YAML input but run the real loader, flag and view; the Optional note covers the helper spec's order) · 10 n/a (static editorial copy, no user content) · 11 ok (plain `h2`/`p` inside the existing `m3-public-nearby` class already used on this page; no new layout or SCSS; the public species page has no system spec) · 12 ok (commit messages, PR text and comments carry no names or emails)
