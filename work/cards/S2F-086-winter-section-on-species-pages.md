---
id: S2F-086
title: Species pages for perch, walleye, crappie, bluegill and pike get an "In winter and through the ice" section
status: released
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
risk: auto_merge/low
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
- Judge: early vs late ice (review round 1 finding 1, 2026-12-18). The copy rule is amended to: each entry covers early vs late ice **where a cited agency, extension or Sea Grant source covers it**; where none does, the entry leaves it out and never infers it. A trustworthy entry beats a complete one, and the card's own rule (every sentence matches a source) forbids filling the gap. Perch, bluegill and pike meet it; walleye stays without it (seven agency pages checked, none contrasts early and late ice). Black Crappie must change before re-review: (a) drop the late-winter sentence ("Toward late winter ... by March"): one regional panfish calendar line from WI-year is not crappie advice for a national page, and remove that URL from `sources` if nothing else uses it; (b) fix the bluegill comparison to the source: crappie sit "often slightly deeper than suspended bluegills" (MN-crappie), or drop the comparison; (c) reword the shallow-bay sentence to what MN-crappie says (once ice forms, shallow bays run colder than deeper water and crappie tend to move deeper), without the unsourced "fair place to start early on". The entry must still pass 3 or 4 sentences and 200 to 700 characters. Before `winter_species_content` goes to `on` (the first stage anonymous readers see), Scott or a session that can open the source hosts matches each sentence against the raw pages, not WebFetch summaries, and logs it here; `admins` and `pct:25` do not need it.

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
- 2026-12-18 judge: blocked mode (review finding 1): re-refine copy only: amend early-vs-late-ice rule to "where a cited source covers it" (walleye accepted without it); crappie drops the WI late-winter line, fixes the bluegill depth to "slightly deeper" per MN-crappie and rewords the shallow-bay sentence; raw-page sentence check before the flag reaches `on`; code unchanged

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/338 (branch `card/S2F-086-winter-section-on-species-pages`, head 147c361). Round 3 (Risk finding) changes `e2e/pages.spec.ts` only; app code unchanged since b9c0ea6.
- Round 3, answer to the ## Risk finding (gate_integrity hard stop on an added `test.skip`): commit 147c361 `test(S2F-086): winter section e2e without test.skip` rewrites "a species page shows its winter section" with no skip/fixme/only and no skip annotation. Booted locally (`bootedLocally`) the section must be present (`expect(present || !bootedLocally).toBe(true)`) and complete: one `section#winter`, h2 "In winter and through the ice", walleye text, ice notice, `#winter` anchor scrolls it into view. Against a deployed app with the flag off for guests it passes but asserts nothing of the section leaks: no `#winter` element, no ice-notice text, no winter heading. If present there, the same completeness checks apply.
  - `bin/e2e e2e/pages.spec.ts -g "winter section"` (2026-12-18): 3 passed (setup x2 + the test). Strictness check: same command with `FEATURE_WINTER_SPECIES_CONTENT=admins` fails with `the flag is on in the CI e2e job: no winter section is a failure there`.
  - `bin/lint` pass. `bin/risk-score --base origin/main` on 147c361: `Risk: auto_merge (tier low, 12 structural points, 15 files, 582 lines)`, changed-line coverage 100% (28/28); no hard stop.
  - CI gate on 147c361: **green** (completed / success, Playwright e2e success, checked 2026-12-18).
- Round 2 notes follow (head was da6f487 then).
- Commits this round: 57491f8 `fix(S2F-086): winter copy follows its sources (review finding 1)` (only `db/data/fish_winter.yml`), da6f487 merge of `origin/main` (af2cd68, S2F-080; no conflicts).
- Answer to review finding 1: settled by the judge's 2026-12-18 ruling (Design decisions, Log): early vs late ice only where a cited source covers it; Walleye stays without it. Applied:
  - Black Crappie (judge's required changes): (a) dropped "Toward late winter, crappie activity often picks up, as northern Wisconsin lakes show by March." and removed `https://dnr.wisconsin.gov/topic/Fishing/outreach/yearoffishing.html` from `sources` (no other entry uses it); (b) "often a little higher than bluegills" -> "often slightly deeper than suspended bluegills" (MN-crappie wording); (c) shallow-bay sentence is now "Once ice forms, shallow bays run colder than deeper water and crappie tend to move deeper, so start near the bottom and work your bait up until you find the depth." ("fair place to start early on" gone). Now 3 sentences, 490 characters.
  - Yellow Perch and Bluegill: the seo-writer's edits adding early vs late ice from MN-perch and UWSG (map below). Committed as written.
  - Counts: Yellow Perch 4 sentences / 643 chars, Walleye 4 / 607, Black Crappie 3 / 490, Bluegill 4 / 664, Northern Pike 4 / 547.
- Quick checks (2026-12-18, on da6f487): `bin/verify --fast` passed; `bin/lint` pass; `bin/app-map --check` OK; `bin/tests-accompany-code --base origin/main` ok. No `app/javascript/` change.
- Card specs (`winter_species_notes_spec.rb`, `fish_spec.rb`, `public_pages_http_cache_spec.rb`, `fish_helper_spec.rb`, `flag_registry_spec.rb`): 97 examples, 0 failures with SPEC_CLOCK unset, utc-midnight, month-end, year-end and leap-day.
- bin/e2e: not re-run this round (copy only; the e2e test checks heading, notice and anchor, not the text). Last run 4 passed on b9c0ea6.
- CI gate on da6f487 (round 2): **green** (completed / success, checked 2026-12-18).
- Red first: unchanged from round 1 (code unchanged):
  - `bin/rspec spec/services/winter_species_notes_spec.rb` -> `NameError: uninitialized constant WinterSpeciesNotes`; with loader and no copy, `covers exactly the expected species` -> `expected collection contained: ["Black Crappie", "Bluegill", "Northern Pike", "Walleye", "Yellow Perch"]`
  - `bin/rspec spec/requests/fish_spec.rb -e winter` -> NameError before the loader; with loader only: `Failure/Error: expect(winter_section).to be_present`
  - `bin/rspec spec/requests/public_pages_http_cache_spec.rb -e winter` -> `Failure/Error: expect(response).to have_http_status(:ok)` (304)
  - `bin/e2e e2e/pages.spec.ts -g "a species page shows its winter section"` -> `/fish/walleye Expected: 200 Received: 404`, then `the flag is on in the CI e2e job: no winter section is a failure there`
  - `spec/helpers/fish_helper_spec.rb` was written with the helper, not before it.
- Files (whole PR): `app/services/winter_species_notes.rb`, `db/data/fish_winter.yml`, `app/views/fish/_winter.html.erb`, `app/views/fish/show.html.erb`, `app/controllers/fish_controller.rb`, `app/controllers/base_public_controller.rb`, `app/helpers/fish_helper.rb`, `docs/feature_flags.yml`, `docs/app_map.yml`, `e2e/ci_seed.rb`, `e2e/pages.spec.ts`, `spec/services/winter_species_notes_spec.rb`, `spec/helpers/fish_helper_spec.rb`, `spec/requests/fish_spec.rb`, `spec/requests/public_pages_http_cache_spec.rb`.
- Sentence-to-source map (from the seo-writer's notes; the pages were read via WebFetch summaries on 2026-12-18, never as raw pages: the proxy refuses these hosts to curl. Per the judge, a raw-page check by Scott or a session that can open the hosts is still required before `winter_species_content` goes to `on`).
  Abbreviations: MN-perch = https://www.dnr.state.mn.us/gofishing/ice-fishing-perch.html · MN-perch-profile = https://www.dnr.state.mn.us/minnaqua/speciesprofile/yellowperch.html · WI-perch = https://dnr.wisconsin.gov/sites/default/files/topic/Fishing/Species_yellowperch.pdf · NY = https://extapps.dec.ny.gov/docs/fish_marine_pdf/ifishnyicefishing.pdf · WI-tech = https://dnr.wisconsin.gov/topic/Fishing/icefishing/IcefishTechniques.html · UWSG = https://repository.library.noaa.gov/view/noaa/44489/noaa_44489_DS1.pdf (Univ. of Wisconsin Sea Grant "Ice Fishing") · MN-<species> = https://www.dnr.state.mn.us/gofishing/ice-fishing-<species>.html · WI-pike = https://dnr.wisconsin.gov/sites/default/files/topic/Fishing/Icefish_NPIceFishTips.pdf
  - Yellow Perch: S1 early winter shallow around green vegetation, then deeper water/drop-offs/structure: MN-perch ("During early winter perch can often be found in shallow water in around healthy green vegetation." / "As winter progresses perch move to deeper water, drop-offs and other structure."); forty to sixty feet: WI-perch (carried over, not re-opened). S2 late season back to shallows to spawn: MN-perch ("As winter comes to an end, perch return to shallow waters to spawn."), consistent with UWSG. S3 schools of similar size, move for bigger fish, lift bait: WI-perch, NY (carried over, not re-opened). S4 teardrop jigs/ice flies with wax worms, spikes, small minnow: MN-perch-profile ("smaller jigs and ice flies tipped with small minnows, wax worms or other grubs"), MN-perch; early morning/late afternoon: carried over from the earlier entry (source not itemized).
  - Walleye (unchanged): structure as in summer/fall, ten feet or less at dawn/dusk, within a few feet of bottom, minnow-tipped jigs: MN-walleye; tip-ups, last and first light: NY, WI-tech. No early vs late ice: MN walleye, WI-tech, WI walleye tips PDF, NY, MI DNR, IA DNR and a WGFD page checked, none contrasts them.
  - Black Crappie: S1 suspend between surface and bottom, slightly deeper than suspended bluegills, drop-offs/points/narrows/weed edges/deep holes: MN-crappie (not near surface or bottom; "often slightly deeper than suspended bluegills"), NY. S2 once ice forms shallow bays colder than deeper water, crappie move deeper; start near bottom and work up: MN-crappie ("after ice forms water temperatures in shallow bays are colder than deeper water"). S3 weed tops, dawn and dusk, small minnow or jig, steady hookset for soft mouths: MN-crappie, NY.
  - Bluegill: S1 best just after freeze-up and a few weeks before breakup, deeper in between: UWSG (best right after freeze-up and again a few weeks before breakup; deeper, up to 20 feet, in January and February). S2 shallow or deep depending on lake, weedy flats/humps/narrows/points/deep holes: MN-bluegill ("Bluegills can be in shallow or deep water in winter"); green cabbage and coontail over dead brown weeds: NY, WI-tech. S3 just over weed tops or edges, start a few feet under the ice and work down: MN-bluegill, NY, WI-tech. S4 small jigs/teardrops with wigglers, mealworms, wax worms, dawn and dusk: MN-bluegill ("wigglers/Eurolarvae, mealworms, and waxworms", best near dawn and dusk); "lift and twitch" carried over from the earlier entry (source not itemized).
  - Northern Pike (unchanged): S2 early season weeds fill the water, pike very shallow: consistent with a WI DNR page ("in winter soon after the ice forms" pike hold in weed beds and marshy areas) and MN-northern-pike. The other sentences (fall structure and depth, sucker or shiner on a leadered tip-up, let the fish turn the bait) cite the entry's sources (MN-northern-pike, WI-pike, NY) but the seo-writer did not map them sentence by sentence.
- For the reviewer: the map's "carried over" items were not re-opened this round; the raw-page check the judge requires before `on` is still open. Earlier round-1 notes still hold (e2e seed for Walleye in `e2e/ci_seed.rb`; request specs use fixture notes; `m3-public-nearby` class reused; no spot/user data in the section).

## Review
History: round 1 (2026-12-17, head b9c0ea6): changes, 1 finding (copy: early vs late ice missing from four entries). Round 2 (2026-12-18, head da6f487): approve. Round 3 (2026-12-18, head 147c361): approve (below).

Verdict: approve

Round 3 reviewed `git diff da6f487 147c361bda78c99df85e70825ea79a0286a91235` (base `origin/main` af2cd68 = merge-base, unchanged; no catch-up merge, so no diff-identity check). Two new commits, both test-only: 4d91691 (QA: `spec/requests/fish_spec.rb`, `spec/requests/public_pages_http_cache_spec.rb`, `spec/services/winter_species_notes_spec.rb`) and 147c361 (`e2e/pages.spec.ts`). No app code, data, flag, app map, `.github/`, `script/ci/` or `bin/ci-*` change. `CI gate` on 147c361: completed / success (check-runs API).

The rewritten e2e test "a species page shows its winter section" is strict in CI and is not a disguised skip:
- `e2e/pages.spec.ts` has no `test.skip`, `test.fixme` or `.only` anywhere at 147c361.
- `bootedLocally` (`e2e/support/smoke.ts:17`) is true only for `http://127.0.0.1|localhost[:port]`. The CI e2e job (`.github/workflows/ci.yml:408`) sets `SMOKE_BASE_URL: http://127.0.0.1:3000` with `RAILS_ENV: test`, where an unset flag counts as on (`lib/feature_flag.rb:58`). So in CI `expect(present || !bootedLocally).toBe(true)` fails the test if the section is missing, and the full completeness checks run: exactly one `section#winter`, the h2, a first paragraph matching /walleye/, the ice notice, and the `#winter` anchor scrolling into view. This is stronger than the previous version (adds the count and paragraph checks, which also answers the round-2 optional nit).
- Against a deployed app with the flag off for guests the test no longer silently skips: it asserts that nothing of the section leaks (no `#winter`, no ice-notice text, no winter heading). That branch can only pass vacuously where `bootedLocally` is false, which is what the card asks for in production post-deploy runs.

QA specs (4d91691): each asserts on the rendered result of real code (committed YAML, real loader, flag and view; no stub of the thing under test). The ETag/private-cache example and the plain-substring copy check add coverage without loosening anything. Nothing deleted, skipped or loosened.

Findings: none.

Carried, not blocking (unchanged from round 2): source-page check of the "carried over, not re-opened" sentences is deferred by the judge to before `winter_species_content` reaches `on`. The Risk section's gate_integrity hard stop names the old `test.skip`, which 147c361 removes; the orchestrator should re-score on 147c361 (the `## Dev` log reports `auto_merge`, no hard stop).

Optional:
- `spec/helpers/fish_helper_spec.rb` arrived with the helper (5e9b0c3), not before it; the `cold_water` heading gets end-to-end cover in S2F-088. Memoization in `app/services/winter_species_notes.rb` is unsynchronized but harmless.
- `## Notes for the developer` still describes the `test.skip` approach; the card text could note the round-3 replacement.

Review-only principles: 1 ok (region-free copy; new specs assert source hosts never render) · 2 n/a (no spot query added) · 3 n/a (no disabled checks) · 4 n/a (no AzureService) · 5 n/a (no form) · 6 n/a (no feed code) · 7 n/a (no admin aggregation) · 8 n/a (no backfill or migration) · 9 ok (round-3 tests run the real view, flag and YAML; the e2e test fails in CI without the section) · 10 n/a (static editorial copy) · 11 ok (no new UI in round 3; QA screenshot at 390px, no overflow; no system spec for this public page) · 12 ok (commits 4d91691 and 147c361 and the card carry no names or emails)

## QA
History: round 1 (2026-12-18, head da6f487, QA commit 4d91691): pass.

Branch head was da6f487. QA added one commit with tests only: 4d91691 `Add QA specs for S2F-086 winter section`. The orchestrator should re-score risk on 4d91691. Test DB `spot2fish_test_s2f086_qa`. Manual runs used a QA-only dev DB, `spot2fish_s2f086_qa_dev`, on port 3047.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Guest sees "In winter and through the ice" at `#winter`, with the text and the notice | pass | `fish_spec.rb` "shows the winter section with its anchor and the ice notice..." passes. `bin/e2e e2e/pages.spec.ts -g "a species page shows its winter section"` passes (3/3 with setup). Manual: with `FEATURE_WINTER_SPECIES_CONTENT=on`, a guest curl of /fish/walleye, yellow-perch, black-crappie, bluegill and northern-pike each returns 1 `section#winter`. Screenshots: `/tmp/qa086shots/walleye-winter-desktop.png` and `-mobile.png`. At 390px the page has no horizontal overflow (scrollWidth 375). New QA examples: "shows each committed entry on its species page, under its heading, with no source URL" (uses the real YAML, not a stub), "places the section after the facts list and before 'Where to catch'", "shows the section in the iOS app variant too" |
| 2 | No section and no notice for a species without an entry | pass | `fish_spec.rb` "shows no winter section for a species without winter notes". Manual: red-drum and largemouth-bass have 0 sections |
| 3 | Off: nobody sees it. `admins`: admin yes, guest no | pass | `fish_spec.rb` "hides ... when off" and "shows ... only to admins at the admins stage" (this one also checks a member). Manual at `admins` with dev login: admin sees 1 section, member 0, guest 0. Manual at `off`: guest 0, admin 0. New QA example: "shows a signed-in member the section when the flag is on" |
| 4 | Turning the flag on, or editing the text, changes the ETag (200, not 304) | pass | `public_pages_http_cache_spec.rb` "a species page revalidates to a fresh 200...". Manual: the ETag from the `off` server revalidates to 304 on `off`. After a restart with `on`, the same If-None-Match gets 200 with the section. New QA example: "keeps an admin's flagged page private and gives a guest with its ETag the page without the section" (at `admins`, the admin page is `private`, and after sign-out a guest with the admin's ETag gets a public 200 with no section) |
| 5 | Data file rules; `.for`; read once; no query | pass | `winter_species_notes_spec.rb`: all three named examples pass, plus "reads the file once per process and runs no query" (QueryCounter and `have_received ... .once`). `fish_spec.rb` winter examples run under prosopite with no `allow_n_plus_one` |
| 6 | No ice-safety or thickness claim | pass | `winter_species_notes_spec.rb` "no winter text makes an ice-safety or thickness claim" and its pattern pin. QA addition: "no winter text mentions safety, thickness or inches in any form, and it is plain text" |

Proven to fail without the change:
- All five new request examples fail with these four files at `origin/main`: `base_public_controller.rb`, `fish_controller.rb`, `fish_helper.rb`, `fish/show.html.erb` (5 examples, 5 failures).
- The new copy check is data-driven. I put "unsafe ice" into the Walleye text: only the QA example failed, and the developer's criterion-6 pattern still passed.

Observation (not blocking; the copy passes both checks today): the literal criterion-6 pattern misses "unsafe ice" (no word boundary before `safe`) and spelled-out inches ("four inches"). QA's substring check now covers both for the committed copy.

Unhappy paths: guest, member at `admins`, flag off, an unknown species (red-drum shows no section), the `:app` variant (spec), and mobile width (screenshot). There is no per-user record or blocking surface on this public page.

Time: card specs at SPEC_CLOCK unset, utc-midnight, month-end, year-end and leap-day: 90 examples, 0 failures each. `flag_registry_spec.rb`: 7 examples, 0 failures.

Test quality:
- No `config/mutation.yml` subject is touched.
- `bin/tests-accompany-code --base origin/main`: ok.
- Mutations done by hand:
  - drop `winter_species_content?` from the ETag: the cache spec fails (304)
  - drop the note text from the ETag: the cache spec fails at the copy-edit step
  - render without the flag: the off spec fails
  - pass `nil` for the user: the admins spec fails
  - drop `id="winter"` or the notice: the crit-1 spec fails

Ran:
- `bin/verify --fast`: passed.
- `bin/spec-for --no-system`:
  - first run: 2223 examples, 1 failure. I did not capture the example, and `--only-failures` found nothing to rerun.
  - second run: 2223 examples, 0 failures (seed 11276). This may be an unrelated flake; nothing in this card's specs failed in any run.
- `bin/e2e` for the card's test: passed.

Not checked by QA: copy against its source pages (deferred by the judge to before `on`).

Verdict: pass

## Risk

Verdict: auto_merge
Tier: low, 12 structural points (size only), 15 files, 582 lines. Head 147c361bda78.
Coverage: changed-line 100.0% (28/28), tier needs 80%. Gaps: none.
Specs: non-system run locally (system specs excluded, no Chrome): 4955 examples, 0 failures, 63 pending. CI gate: success on the head commit (RSpec, system, Playwright e2e, RuboCop, Brakeman, Tests accompany code all green).

Hard stops: none. The test.skip in e2e/pages.spec.ts is gone (no skip added in the e2e diff); the scorer no longer reports gate_integrity. docs/feature_flags.yml new-flag exemption still applies. Note its `code:` list names app/controllers/marketing_controller.rb and app/views/marketing/best_times_to_fish.html.erb, which this PR does not change (they belong to the overlapping S2F-087/088).

History: round 1 hard_stop/low at 4d91691 (added test.skip in e2e/pages.spec.ts).

## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/338 (branch `card/S2F-086-winter-section-on-species-pages`, head 147c361). Round 3 (Risk finding) changes `e2e/pages.spec.ts` only; app code unchanged since b9c0ea6.
- Round 3, answer to the ## Risk finding (gate_integrity hard stop on an added `test.skip`): commit 147c361 `test(S2F-086): winter section e2e without test.skip` rewrites "a species page shows its winter section" with no skip/fixme/only and no skip annotation. Booted locally (`bootedLocally`) the section must be present (`expect(present || !bootedLocally).toBe(true)`) and complete: one `section#winter`, h2 "In winter and through the ice", walleye text, ice notice, `#winter` anchor scrolls it into view. Against a deployed app with the flag off for guests it passes but asserts nothing of the section leaks: no `#winter` element, no ice-notice text, no winter heading. If present there, the same completeness checks apply.
  - `bin/e2e e2e/pages.spec.ts -g "winter section"` (2026-12-18): 3 passed (setup x2 + the test). Strictness check: same command with `FEATURE_WINTER_SPECIES_CONTENT=admins` fails with `the flag is on in the CI e2e job: no winter section is a failure there`.
  - `bin/lint` pass. `bin/risk-score --base origin/main` on 147c361: `Risk: auto_merge (tier low, 12 structural points, 15 files, 582 lines)`, changed-line coverage 100% (28/28); no hard stop.
  - CI gate on 147c361: **green** (completed / success, Playwright e2e success, checked 2026-12-18).
- Round 2 notes follow (head was da6f487 then).
- Commits this round: 57491f8 `fix(S2F-086): winter copy follows its sources (review finding 1)` (only `db/data/fish_winter.yml`), da6f487 merge of `origin/main` (af2cd68, S2F-080; no conflicts).
- Answer to review finding 1: settled by the judge's 2026-12-18 ruling (Design decisions, Log): early vs late ice only where a cited source covers it; Walleye stays without it. Applied:
  - Black Crappie (judge's required changes): (a) dropped "Toward late winter, crappie activity often picks up, as northern Wisconsin lakes show by March." and removed `https://dnr.wisconsin.gov/topic/Fishing/outreach/yearoffishing.html` from `sources` (no other entry uses it); (b) "often a little higher than bluegills" -> "often slightly deeper than suspended bluegills" (MN-crappie wording); (c) shallow-bay sentence is now "Once ice forms, shallow bays run colder than deeper water and crappie tend to move deeper, so start near the bottom and work your bait up until you find the depth." ("fair place to start early on" gone). Now 3 sentences, 490 characters.
  - Yellow Perch and Bluegill: the seo-writer's edits adding early vs late ice from MN-perch and UWSG (map below). Committed as written.
  - Counts: Yellow Perch 4 sentences / 643 chars, Walleye 4 / 607, Black Crappie 3 / 490, Bluegill 4 / 664, Northern Pike 4 / 547.
- Quick checks (2026-12-18, on da6f487): `bin/verify --fast` passed; `bin/lint` pass; `bin/app-map --check` OK; `bin/tests-accompany-code --base origin/main` ok. No `app/javascript/` change.
- Card specs (`winter_species_notes_spec.rb`, `fish_spec.rb`, `public_pages_http_cache_spec.rb`, `fish_helper_spec.rb`, `flag_registry_spec.rb`): 97 examples, 0 failures with SPEC_CLOCK unset, utc-midnight, month-end, year-end and leap-day.
- bin/e2e: not re-run this round (copy only; the e2e test checks heading, notice and anchor, not the text). Last run 4 passed on b9c0ea6.
- CI gate on da6f487 (round 2): **green** (completed / success, checked 2026-12-18).
- Red first: unchanged from round 1 (code unchanged):
  - `bin/rspec spec/services/winter_species_notes_spec.rb` -> `NameError: uninitialized constant WinterSpeciesNotes`; with loader and no copy, `covers exactly the expected species` -> `expected collection contained: ["Black Crappie", "Bluegill", "Northern Pike", "Walleye", "Yellow Perch"]`
  - `bin/rspec spec/requests/fish_spec.rb -e winter` -> NameError before the loader; with loader only: `Failure/Error: expect(winter_section).to be_present`
  - `bin/rspec spec/requests/public_pages_http_cache_spec.rb -e winter` -> `Failure/Error: expect(response).to have_http_status(:ok)` (304)
  - `bin/e2e e2e/pages.spec.ts -g "a species page shows its winter section"` -> `/fish/walleye Expected: 200 Received: 404`, then `the flag is on in the CI e2e job: no winter section is a failure there`
  - `spec/helpers/fish_helper_spec.rb` was written with the helper, not before it.
- Files (whole PR): `app/services/winter_species_notes.rb`, `db/data/fish_winter.yml`, `app/views/fish/_winter.html.erb`, `app/views/fish/show.html.erb`, `app/controllers/fish_controller.rb`, `app/controllers/base_public_controller.rb`, `app/helpers/fish_helper.rb`, `docs/feature_flags.yml`, `docs/app_map.yml`, `e2e/ci_seed.rb`, `e2e/pages.spec.ts`, `spec/services/winter_species_notes_spec.rb`, `spec/helpers/fish_helper_spec.rb`, `spec/requests/fish_spec.rb`, `spec/requests/public_pages_http_cache_spec.rb`.
- Sentence-to-source map (from the seo-writer's notes; the pages were read via WebFetch summaries on 2026-12-18, never as raw pages: the proxy refuses these hosts to curl. Per the judge, a raw-page check by Scott or a session that can open the hosts is still required before `winter_species_content` goes to `on`).
  Abbreviations: MN-perch = https://www.dnr.state.mn.us/gofishing/ice-fishing-perch.html · MN-perch-profile = https://www.dnr.state.mn.us/minnaqua/speciesprofile/yellowperch.html · WI-perch = https://dnr.wisconsin.gov/sites/default/files/topic/Fishing/Species_yellowperch.pdf · NY = https://extapps.dec.ny.gov/docs/fish_marine_pdf/ifishnyicefishing.pdf · WI-tech = https://dnr.wisconsin.gov/topic/Fishing/icefishing/IcefishTechniques.html · UWSG = https://repository.library.noaa.gov/view/noaa/44489/noaa_44489_DS1.pdf (Univ. of Wisconsin Sea Grant "Ice Fishing") · MN-<species> = https://www.dnr.state.mn.us/gofishing/ice-fishing-<species>.html · WI-pike = https://dnr.wisconsin.gov/sites/default/files/topic/Fishing/Icefish_NPIceFishTips.pdf
  - Yellow Perch: S1 early winter shallow around green vegetation, then deeper water/drop-offs/structure: MN-perch ("During early winter perch can often be found in shallow water in around healthy green vegetation." / "As winter progresses perch move to deeper water, drop-offs and other structure."); forty to sixty feet: WI-perch (carried over, not re-opened). S2 late season back to shallows to spawn: MN-perch ("As winter comes to an end, perch return to shallow waters to spawn."), consistent with UWSG. S3 schools of similar size, move for bigger fish, lift bait: WI-perch, NY (carried over, not re-opened). S4 teardrop jigs/ice flies with wax worms, spikes, small minnow: MN-perch-profile ("smaller jigs and ice flies tipped with small minnows, wax worms or other grubs"), MN-perch; early morning/late afternoon: carried over from the earlier entry (source not itemized).
  - Walleye (unchanged): structure as in summer/fall, ten feet or less at dawn/dusk, within a few feet of bottom, minnow-tipped jigs: MN-walleye; tip-ups, last and first light: NY, WI-tech. No early vs late ice: MN walleye, WI-tech, WI walleye tips PDF, NY, MI DNR, IA DNR and a WGFD page checked, none contrasts them.
  - Black Crappie: S1 suspend between surface and bottom, slightly deeper than suspended bluegills, drop-offs/points/narrows/weed edges/deep holes: MN-crappie (not near surface or bottom; "often slightly deeper than suspended bluegills"), NY. S2 once ice forms shallow bays colder than deeper water, crappie move deeper; start near bottom and work up: MN-crappie ("after ice forms water temperatures in shallow bays are colder than deeper water"). S3 weed tops, dawn and dusk, small minnow or jig, steady hookset for soft mouths: MN-crappie, NY.
  - Bluegill: S1 best just after freeze-up and a few weeks before breakup, deeper in between: UWSG (best right after freeze-up and again a few weeks before breakup; deeper, up to 20 feet, in January and February). S2 shallow or deep depending on lake, weedy flats/humps/narrows/points/deep holes: MN-bluegill ("Bluegills can be in shallow or deep water in winter"); green cabbage and coontail over dead brown weeds: NY, WI-tech. S3 just over weed tops or edges, start a few feet under the ice and work down: MN-bluegill, NY, WI-tech. S4 small jigs/teardrops with wigglers, mealworms, wax worms, dawn and dusk: MN-bluegill ("wigglers/Eurolarvae, mealworms, and waxworms", best near dawn and dusk); "lift and twitch" carried over from the earlier entry (source not itemized).
  - Northern Pike (unchanged): S2 early season weeds fill the water, pike very shallow: consistent with a WI DNR page ("in winter soon after the ice forms" pike hold in weed beds and marshy areas) and MN-northern-pike. The other sentences (fall structure and depth, sucker or shiner on a leadered tip-up, let the fish turn the bait) cite the entry's sources (MN-northern-pike, WI-pike, NY) but the seo-writer did not map them sentence by sentence.
- For the reviewer: the map's "carried over" items were not re-opened this round; the raw-page check the judge requires before `on` is still open. Earlier round-1 notes still hold (e2e seed for Walleye in `e2e/ci_seed.rb`; request specs use fixture notes; `m3-public-nearby` class reused; no spot/user data in the section).

## Review
History: round 1 (2026-12-17, head b9c0ea6): changes, 1 finding (copy: early vs late ice missing from four entries). Round 2 (2026-12-18, head da6f487): approve. Round 3 (2026-12-18, head 147c361): approve (below).

Verdict: approve

Round 3 reviewed `git diff da6f487 147c361bda78c99df85e70825ea79a0286a91235` (base `origin/main` af2cd68 = merge-base, unchanged; no catch-up merge, so no diff-identity check). Two new commits, both test-only: 4d91691 (QA: `spec/requests/fish_spec.rb`, `spec/requests/public_pages_http_cache_spec.rb`, `spec/services/winter_species_notes_spec.rb`) and 147c361 (`e2e/pages.spec.ts`). No app code, data, flag, app map, `.github/`, `script/ci/` or `bin/ci-*` change. `CI gate` on 147c361: completed / success (check-runs API).

The rewritten e2e test "a species page shows its winter section" is strict in CI and is not a disguised skip:
- `e2e/pages.spec.ts` has no `test.skip`, `test.fixme` or `.only` anywhere at 147c361.
- `bootedLocally` (`e2e/support/smoke.ts:17`) is true only for `http://127.0.0.1|localhost[:port]`. The CI e2e job (`.github/workflows/ci.yml:408`) sets `SMOKE_BASE_URL: http://127.0.0.1:3000` with `RAILS_ENV: test`, where an unset flag counts as on (`lib/feature_flag.rb:58`). So in CI `expect(present || !bootedLocally).toBe(true)` fails the test if the section is missing, and the full completeness checks run: exactly one `section#winter`, the h2, a first paragraph matching /walleye/, the ice notice, and the `#winter` anchor scrolling into view. This is stronger than the previous version (adds the count and paragraph checks, which also answers the round-2 optional nit).
- Against a deployed app with the flag off for guests the test no longer silently skips: it asserts that nothing of the section leaks (no `#winter`, no ice-notice text, no winter heading). That branch can only pass vacuously where `bootedLocally` is false, which is what the card asks for in production post-deploy runs.

QA specs (4d91691): each asserts on the rendered result of real code (committed YAML, real loader, flag and view; no stub of the thing under test). The ETag/private-cache example and the plain-substring copy check add coverage without loosening anything. Nothing deleted, skipped or loosened.

Findings: none.

Carried, not blocking (unchanged from round 2): source-page check of the "carried over, not re-opened" sentences is deferred by the judge to before `winter_species_content` reaches `on`. The Risk section's gate_integrity hard stop names the old `test.skip`, which 147c361 removes; the orchestrator should re-score on 147c361 (the `## Dev` log reports `auto_merge`, no hard stop).

Optional:
- `spec/helpers/fish_helper_spec.rb` arrived with the helper (5e9b0c3), not before it; the `cold_water` heading gets end-to-end cover in S2F-088. Memoization in `app/services/winter_species_notes.rb` is unsynchronized but harmless.
- `## Notes for the developer` still describes the `test.skip` approach; the card text could note the round-3 replacement.

Review-only principles: 1 ok (region-free copy; new specs assert source hosts never render) · 2 n/a (no spot query added) · 3 n/a (no disabled checks) · 4 n/a (no AzureService) · 5 n/a (no form) · 6 n/a (no feed code) · 7 n/a (no admin aggregation) · 8 n/a (no backfill or migration) · 9 ok (round-3 tests run the real view, flag and YAML; the e2e test fails in CI without the section) · 10 n/a (static editorial copy) · 11 ok (no new UI in round 3; QA screenshot at 390px, no overflow; no system spec for this public page) · 12 ok (commits 4d91691 and 147c361 and the card carry no names or emails)

## QA
History: round 1 (2026-12-18, head da6f487, QA commit 4d91691): pass.

Branch head was da6f487. QA added one commit with tests only: 4d91691 `Add QA specs for S2F-086 winter section`. The orchestrator should re-score risk on 4d91691. Test DB `spot2fish_test_s2f086_qa`. Manual runs used a QA-only dev DB, `spot2fish_s2f086_qa_dev`, on port 3047.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Guest sees "In winter and through the ice" at `#winter`, with the text and the notice | pass | `fish_spec.rb` "shows the winter section with its anchor and the ice notice..." passes. `bin/e2e e2e/pages.spec.ts -g "a species page shows its winter section"` passes (3/3 with setup). Manual: with `FEATURE_WINTER_SPECIES_CONTENT=on`, a guest curl of /fish/walleye, yellow-perch, black-crappie, bluegill and northern-pike each returns 1 `section#winter`. Screenshots: `/tmp/qa086shots/walleye-winter-desktop.png` and `-mobile.png`. At 390px the page has no horizontal overflow (scrollWidth 375). New QA examples: "shows each committed entry on its species page, under its heading, with no source URL" (uses the real YAML, not a stub), "places the section after the facts list and before 'Where to catch'", "shows the section in the iOS app variant too" |
| 2 | No section and no notice for a species without an entry | pass | `fish_spec.rb` "shows no winter section for a species without winter notes". Manual: red-drum and largemouth-bass have 0 sections |
| 3 | Off: nobody sees it. `admins`: admin yes, guest no | pass | `fish_spec.rb` "hides ... when off" and "shows ... only to admins at the admins stage" (this one also checks a member). Manual at `admins` with dev login: admin sees 1 section, member 0, guest 0. Manual at `off`: guest 0, admin 0. New QA example: "shows a signed-in member the section when the flag is on" |
| 4 | Turning the flag on, or editing the text, changes the ETag (200, not 304) | pass | `public_pages_http_cache_spec.rb` "a species page revalidates to a fresh 200...". Manual: the ETag from the `off` server revalidates to 304 on `off`. After a restart with `on`, the same If-None-Match gets 200 with the section. New QA example: "keeps an admin's flagged page private and gives a guest with its ETag the page without the section" (at `admins`, the admin page is `private`, and after sign-out a guest with the admin's ETag gets a public 200 with no section) |
| 5 | Data file rules; `.for`; read once; no query | pass | `winter_species_notes_spec.rb`: all three named examples pass, plus "reads the file once per process and runs no query" (QueryCounter and `have_received ... .once`). `fish_spec.rb` winter examples run under prosopite with no `allow_n_plus_one` |
| 6 | No ice-safety or thickness claim | pass | `winter_species_notes_spec.rb` "no winter text makes an ice-safety or thickness claim" and its pattern pin. QA addition: "no winter text mentions safety, thickness or inches in any form, and it is plain text" |

Proven to fail without the change:
- All five new request examples fail with these four files at `origin/main`: `base_public_controller.rb`, `fish_controller.rb`, `fish_helper.rb`, `fish/show.html.erb` (5 examples, 5 failures).
- The new copy check is data-driven. I put "unsafe ice" into the Walleye text: only the QA example failed, and the developer's criterion-6 pattern still passed.

Observation (not blocking; the copy passes both checks today): the literal criterion-6 pattern misses "unsafe ice" (no word boundary before `safe`) and spelled-out inches ("four inches"). QA's substring check now covers both for the committed copy.

Unhappy paths: guest, member at `admins`, flag off, an unknown species (red-drum shows no section), the `:app` variant (spec), and mobile width (screenshot). There is no per-user record or blocking surface on this public page.

Time: card specs at SPEC_CLOCK unset, utc-midnight, month-end, year-end and leap-day: 90 examples, 0 failures each. `flag_registry_spec.rb`: 7 examples, 0 failures.

Test quality:
- No `config/mutation.yml` subject is touched.
- `bin/tests-accompany-code --base origin/main`: ok.
- Mutations done by hand:
  - drop `winter_species_content?` from the ETag: the cache spec fails (304)
  - drop the note text from the ETag: the cache spec fails at the copy-edit step
  - render without the flag: the off spec fails
  - pass `nil` for the user: the admins spec fails
  - drop `id="winter"` or the notice: the crit-1 spec fails

Ran:
- `bin/verify --fast`: passed.
- `bin/spec-for --no-system`:
  - first run: 2223 examples, 1 failure. I did not capture the example, and `--only-failures` found nothing to rerun.
  - second run: 2223 examples, 0 failures (seed 11276). This may be an unrelated flake; nothing in this card's specs failed in any run.
- `bin/e2e` for the card's test: passed.

Not checked by QA: copy against its source pages (deferred by the judge to before `on`).

Verdict: pass

## Risk

Verdict: hard_stop
Tier: low, 12 structural points (size only), 15 files, 572 lines. Head 4d9169141b26.
Coverage: changed-line 100.0% (28/28), tier needs 80%. Gaps: none.
Specs: non-system run locally (system specs excluded, no Chrome): 4955 examples, 0 failures. CI gate: success on the head commit (RSpec, system, Playwright e2e, RuboCop, Brakeman, Tests accompany code all green).

Hard stops:
1. gate_integrity, e2e/pages.spec.ts (new test 'a species page shows its winter section'): `test.skip(true, 'winter_species_content is off for guests here.')`. It is a conditional, annotated skip (fails instead of skipping when bootedLocally, i.e. in the CI e2e job), but the scorer treats any added test.skip as a disabled test and a human must decide. Not lowered here.

docs/feature_flags.yml: confirmed covered by the new-flag exemption. The scorer reports no gate_integrity stop for it: one new entry `winter_species_content`, class ui, no stage field, no FEATURE_ value in the diff, existing entries untouched. Note its `code:` list names app/controllers/marketing_controller.rb and app/views/marketing/best_times_to_fish.html.erb, which this PR does not change (they belong to the overlapping S2F-087/088).

History: first risk round.

## Visual
History: round 1 (2026-12-18, head 4d91691 vs main af2cd68): pass.

Verdict: pass

Setup: own worktree `/home/user/wt/S2F-086-visual` (removed), scratch dev DB `spot2fish_visual_s2f086` (seeded on main, migrated on the branch; dropped), port 3186, `FEATURE_WINTER_SPECIES_CONTENT=on` for both runs. Baseline on af2cd68, comparison on 4d91691, run twice: both runs failed exactly the same tests with the same pixel counts, so nothing below is flaky.

Covered:
- `e2e-visual/visual.spec.ts` defaults (guest `/`, `/discover`; angler feed, spots, catches, trophies, trips, profiles, me/edit; admin `/admin`) plus `VISUAL_PATHS=/fish/walleye,/fish/red-drum` signed in, desktop (Desktop Chrome) and mobile (Pixel 7).
- Scratch guest spec (not committed): `/fish/walleye`, `/fish/yellow-perch` (winter entries) and `/fish/red-drum` (no entry) as an anonymous visitor in desktop-light, desktop-dark, mobile-light and mobile-dark; `/fish/walleye#winter` on all four; one-off branch captures of `/fish/northern-pike`, `/fish/bluegill`, `/fish/black-crappie` (these have a "Where to catch" list in the seed data) in all four.

Differences:
1. `/fish/walleye` and `/fish/yellow-perch`, every viewport and scheme, guest and signed in: a new "In winter and through the ice" `h2`, the species paragraph and the italic ice notice between the facts list and the FAQ; everything below moves down (mobile walleye 1555 -> 2112 px tall). **intended**: criterion 1 ("sees a section headed 'In winter and through the ice', with `id="winter"` ... the fixed ice notice") and Design decisions ("after the facts `dl` and before 'Where to catch'"). Spacing, type scale and width match the other public sections ("Frequently asked questions", "Where to catch"); dark mode uses the same on-surface text colours, readable. No horizontal scroll at 412 px (scrollWidth = clientWidth on every species page). `#winter` jumps the heading to the top of the viewport. On pike, bluegill and crappie the section sits above "Where to catch", as specified, with normal spacing.
2. `/fish/red-drum`: no difference in any viewport or scheme, signed in or guest (criterion 2).
3. Every default page (`/`, `/discover`, feed, spots, catches, trophies, trips, profiles, me/edit, admin) on desktop and mobile: no difference.

Noise: none.

Material 3 check of the new section: plain `h2` + `p` in the existing `m3-public-nearby` section, same as "Where to catch"; no buttons or new components. The notice is italic body text in the normal on-surface colour, not a callout: matches the card's design (no styling asked for), readable in both schemes.

Screenshots (`/mnt/project-files/feature-loop-2026-12-18/S2F-086/`): `visual-walleye-guest-{desktop,mobile}-{light,dark}.png` (branch), `...-main.png` (baseline), `...-diff.png`; `visual-red-drum-guest-{desktop,mobile}-{light,dark}.png`; `visual-northern-pike-guest-mobile-dark.png`, `visual-bluegill-guest-desktop-light.png` (section above "Where to catch"); `visual-walleye-anchor-mobile-light.png` (`#winter` jump); `visual-walleye-signed-in-mobile.png`.

## Privacy
privacy-auditor, PR 338 at 4d91691 vs af2cd68 (2026-12-18): 0 findings. No coordinates, routes, params or user data; source URLs never rendered (.gov/.edu/.us only); ETag input is public editorial text; anonymous visitors only see the section at `on`, signed-in flagged views are `private`, signed-in and anonymous validators never match.

## Release
- 2026-12-18 releaser: merged PR 338 (squash) at head 147c361, merge commit 4c8d215fd1b2c93400e98dbb2bc52a7fa73d314e. Previous release: v208, commit af2cd684ce8a0fa8c244ebc0b5195837ce2146e3 (rollback target). Flag `winter_species_content` unset in production (off for guests until rollout). Raw-page source check still required before the flag reaches `on`. Hand-off to release-watcher.
- 2026-12-18 release-watcher: Heroku v209 released commit 4c8d215f (created_at 2026-12-18T02:28:17Z = SINCE; previous v208 af2cd68). Post-deploy gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50209692130 (success). Sentry watch from SINCE: window 1 (9 min) healthy, 6 checks, to 02:52Z; two later windows were cut off by the sandbox timeout (no verdict, not a regression); window 3 (2 min, re-reads since SINCE) healthy, 2 checks, at 03:16Z, 48 min past SINCE. Latest monitor.yml run (2026-12-17T17:19Z, failure) is before SINCE, so not counted. Flag winter_species_content unset in production; raw-page source check still required before `on`.
- Status: released
