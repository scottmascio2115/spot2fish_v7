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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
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
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/338 (branch `card/S2F-086-winter-section-on-species-pages`, head f3541a7)
- **BLOCKER: the copy.** The card requires the five entries to be written from state agency / extension pages the developer actually read. This session's network policy refused every such host (dnr.state.mn.us, dnr.wisconsin.gov, michigan.gov, dec.ny.gov, in.gov, extension.psu.edu: proxy 403, and the proxy says not to probe further), and no agency text exists in the repo outside `work/market/` (which the card forbids). So no species was written and none was invented: `db/data/fish_winter.yml` ships with its documented format and an empty list. Yellow Perch, Walleye, Black Crappie, Bluegill and Northern Pike are all left out. Needed to finish: a session that can read those hosts (or Scott allowing them), then add the five entries; no code change is needed.
- Red on purpose until the copy lands (not flakes; do not skip): `spec/services/winter_species_notes_spec.rb:42` "covers exactly the expected species" and `e2e/pages.spec.ts` "a species page shows its winter section" (the CI e2e app has the flag on, so no section on /fish/walleye fails). So `CI gate` will be red on this head.
- Quick checks (2026-12-17): `bin/lint` pass; `bin/verify --fast` 2217 examples, 1 failure (the copy example above only; Azurite examples pending locally); `bin/tests-accompany-code --base origin/main` ok; `bin/changed-lines-coverage --only ruby` ok (28/28 lines, 8/8 arms); rubocop clean on changed files; `bin/test-hygiene` clean; `spec/agent_loop/flag_registry_spec.rb` 7/7; `bin/app-map --check` OK. No `app/javascript/` change, no `config/mutation.yml` subject touched. SPEC_CLOCK utc-midnight / month-end / year-end / leap-day: same result each (only the copy example fails).
- CI gate on f3541a7: **red**, only from the two copy-dependent tests: `RSpec (non-system)` 4878 examples, 1 failure (`winter_species_notes_spec.rb:42`), and `Playwright e2e` 1 failed (`pages.spec.ts:113` "a species page shows its winter section"); every other check green (RuboCop, lint, Tests accompany code, Changed JS lines, RSpec (system), runtime smoke, rollback safety, upgrade path, Heroku build, ...).
- Red first:
  - `bin/rspec spec/services/winter_species_notes_spec.rb` -> `NameError: uninitialized constant WinterSpeciesNotes` (before the loader); after the loader, `covers exactly the expected species` -> `expected collection contained: ["Black Crappie", "Bluegill", "Northern Pike", "Walleye", "Yellow Perch"]` (still red: copy)
  - `bin/rspec spec/requests/fish_spec.rb -e winter` -> NameError before the loader; with the loader only: "shows the winter section with its anchor..." and "...only to admins at the admins stage" -> `Failure/Error: expect(winter_section).to be_present`
  - `bin/rspec spec/requests/public_pages_http_cache_spec.rb -e winter` -> `Failure/Error: expect(response).to have_http_status(:ok)` (304: ETag did not move)
  - `bin/e2e e2e/pages.spec.ts -g "a species page shows its winter section"` -> first `/fish/walleye Expected: 200 Received: 404` (CI seed had no Walleye; fixed in `e2e/ci_seed.rb`), then `the flag is on in the CI e2e job: no winter section is a failure there`
  - `spec/helpers/fish_helper_spec.rb` (both headings) was written with the helper, not before it.
- bin/e2e: with a local-only placeholder Walleye entry (never committed) `bin/e2e e2e/pages.spec.ts -g "species page"` 4 passed (heading, notice, `#winter` in viewport); on the real head 1 failed (copy) 3 passed. Local runs needed `PLAYWRIGHT_BROWSERS_PATH` pointing at a /tmp alias of the installed headless shell (build 1243 vs expected 1255); CI is unaffected.
- Files: `app/services/winter_species_notes.rb` (new), `db/data/fish_winter.yml` (new, empty), `app/views/fish/_winter.html.erb` (new), `app/views/fish/show.html.erb`, `app/controllers/fish_controller.rb`, `app/controllers/base_public_controller.rb`, `app/helpers/fish_helper.rb`, `docs/feature_flags.yml`, `docs/app_map.yml`, `e2e/ci_seed.rb`, `e2e/pages.spec.ts`, `spec/services/winter_species_notes_spec.rb` (new), `spec/helpers/fish_helper_spec.rb` (new), `spec/requests/fish_spec.rb`, `spec/requests/public_pages_http_cache_spec.rb`.
- For the reviewer: (1) the card's note "the e2e DB is seeded from fish_species.yml" is wrong: `bin/e2e` and the CI job run only `e2e/ci_seed.rb`, so I seed Walleye there. (2) `FishController#show` always loads the note (file-only, no query) and the view gates on `winter_species_content?`; the ETag carries `[winter_species_content?, note&.text]` as the card says. With the flag gating in the controller instead, `bin/changed-lines-coverage` flags the `helper_method` line as never called. (3) Request specs give the loader fixture notes (stubbing `YAML.safe_load_file` for `WinterSpeciesNotes::PATH` + `reset!`), so they don't depend on the copy. (4) The section uses the existing `m3-public-nearby` class; no new SCSS. (5) No spot, coordinate or user data in the section; spots query untouched.
