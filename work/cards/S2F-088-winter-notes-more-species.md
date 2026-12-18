---
id: S2F-088
title: Winter and cold-water sections for pumpkinseed, the trouts, the basses and channel catfish
status: in_review
idea: I-052
branch: card/S2F-088-winter-notes-more-species
depends_on: [S2F-086]
touches_schema: false
ios: false
flag: winter_species_content
hard_stop: []
overlaps: [S2F-086]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 341
---

## Why
S2F-086 adds the winter section and the copy for the five core ice species. Idea I-052 also names pumpkinseed, lake trout, rainbow trout and brook trout (ice) plus cold-water notes for largemouth bass, smallmouth bass and channel catfish. This card adds their copy to `db/data/fish_winter.yml`, so their species pages get the section too. The idea's thin-content rule applies: every entry must be real, specific copy, or the species is left out. This card is copy only.

## Acceptance criteria
1. `db/data/fish_winter.yml` adds entries for Pumpkinseed, Lake Trout, Rainbow Trout and Brook Trout with `setting: ice`, and for Largemouth Bass, Smallmouth Bass and Channel Catfish with `setting: cold_water`. A species is left out only if its copy cannot be sourced (see Design decisions). The spec's expected-name list equals the five S2F-086 species plus the species added here.
   Verify: unit: `spec/services/winter_species_notes_spec.rb` "covers exactly the expected species"
2. Every new entry passes the S2F-086 rules: its name matches a catalog species, it has 3 or 4 sentences and 200 to 700 characters, and it cites at least one `https` source on a `.gov`, `.edu` or `.us` host.
   Verify: unit: `spec/services/winter_species_notes_spec.rb` "every entry names a catalog species, has 3 or 4 sentences, a valid setting and an agency or university source"
3. No new entry makes an ice-safety or thickness claim.
   Verify: unit: `spec/services/winter_species_notes_spec.rb` "no winter text makes an ice-safety or thickness claim"
4. With the flag on, `/fish/largemouth-bass` shows a section headed "In winter and cold water" with the ice notice, and `/fish/lake-trout` shows "In winter and through the ice".
   Verify: integration: `spec/requests/fish_spec.rb` "a cold-water species gets the cold-water heading" and "an ice species gets the ice heading"

## Design decisions
- **Who writes the copy, and how:** the developer, by hand, following the same rules as S2F-086. Use only sources they have read: state fish and wildlife agency pages and university extension or Sea Grant pages, cited in `sources`. Never use fishing apps, fishing media, `work/market/` pages or AI drafting. Each entry covers where the species holds in cold water (and under the ice, for `ice` entries), how its behaviour and bite change through the cold season, and common baits or presentations, specific to that species. For the `cold_water` species, describe open-water winter fishing (slow presentations, deeper wintering areas, warm-water discharges or sunny banks where an agency source supports it). Do not frame them as ice targets.
- **Leaving a species out:** if the developer cannot find an agency or university source that supports specific advice for a species, the species is left out of the file and the expected-name list. The `## Dev` section must name it and give the reason. The reviewer checks the expected list against this card.
- No ice-safety claims. The fixed ice notice from S2F-086 is the only text about ice conditions.
- No code change beyond the YAML file and specs. The heading text and the notice come from S2F-086.

## Out of scope
- Any other species (for example white crappie, muskellunge or brown trout). That needs a new idea, not scope added to this card.
- Code, layout, flag or caching changes.
- `/seo-refresh` (Scott-run, optional, later).

## Notes for the developer
- Files: `db/data/fish_winter.yml`, `spec/services/winter_species_notes_spec.rb`, `spec/requests/fish_spec.rb`, `e2e/pages.spec.ts`.
- Bass and catfish species pages: their existing `description` in `fish_species.yml` describes warm-water habits. The winter text should complement it, not contradict it.
- The best-times line (S2F-087) picks up new species automatically. Nothing needs to change there.
- Invariants: no spot, coordinate or user data in copy. No AI use.

## Log
- 2026-12-17 refiner: created from I-052 Slice 1
- 2026-12-17 judge: approve (gate 1 round 1); dev after S2F-086 merges

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/341 (head d731ee5; round 1 was 4372ec5)
- Quick checks (2026-12-18): `bin/verify --fast` pass, `bin/lint` pass, `bin/tests-accompany-code --base origin/main` pass (no app/lib change). Specs run green under SPEC_CLOCK default, utc-midnight, month-end, year-end and leap-day (26 examples, 0 failures). No dated records are created.
- Quick checks after review fixes (2026-12-18): `bin/verify --fast` pass (2226 examples, 0 failures), `bin/lint` pass, `bin/tests-accompany-code --base origin/main` pass. Winter specs 26 examples, 0 failures under default, utc-midnight, month-end, year-end and leap-day.
- CI gate: green on 4372ec5 (2026-12-18); green on d731ee5 (2026-12-18)
- Red first (commit `test(S2F-088): failing specs for criteria 1 and 4`, run before the data commit):
  - `bin/rspec spec/services/winter_species_notes_spec.rb:44` "covers exactly the expected species": `expected collection contained: [... "Brook Trout", "Channel Catfish", "Lake Trout", "Largemouth Bass", ...]` (missing the seven)
  - `bin/rspec spec/services/winter_species_notes_spec.rb:49` "files the trouts and pumpkinseed under ice ...": `expected: ["ice", "ice", "ice", "ice"] got: [nil, nil, nil, nil]`
  - `bin/rspec spec/requests/fish_spec.rb:192` "a cold-water species gets the cold-water heading": `expected nil.present? to be truthy, got false`
  - `bin/rspec spec/requests/fish_spec.rb:204` "an ice species gets the ice heading": `expected nil.present? to be truthy, got false`
  - `bin/e2e e2e/pages.spec.ts -g "a cold-water species page shows its winter section"` with `db/data/fish_winter.yml` from 0794144 (data absent): `Error: the flag is on in the CI e2e job: no winter section is a failure there` / `Expected: true Received: false` at pages.spec.ts:147
- e2e: `e2e/pages.spec.ts` "a cold-water species page shows its winter section" (read-only, `/fish/largemouth-bass`, same `bootedLocally` pattern as the walleye test, no skip). `bin/e2e e2e/pages.spec.ts -g "winter section"`: 2 passed (walleye + largemouth) on d731ee5.
- Files: `db/data/fish_winter.yml`, `spec/services/winter_species_notes_spec.rb`, `spec/requests/fish_spec.rb`, `e2e/pages.spec.ts`. `docs/app_map.yml` needed no change because no files were added.
- Species left out: none. All seven have entries.
- For the reviewer:
  - Oklahoma ODWC (`wildlifedepartment.com/fishing/winter-fishing-tips`) is a state fish and wildlife agency on a .com host. Under the design decision it is an allowed source. Criterion 2 needs at least one https .gov/.edu/.us host per entry, and both entries that cite ODWC have one: Largemouth Bass (maine.gov, virginia.gov) and Channel Catfish (iowadnr.gov). So ODWC stays as an extra citation.
  - Largemouth Bass sentence 1 (near-shore part) rests on Maine's generic "bass" wording, and Pumpkinseed sentences 1, 2 and 4 rest partly on Maine's generic "sunfish" wording. WI DNR's pumpkinseed PDF backs the species-specific habitat and the "grubs early, less active mid to late winter" line.
  - Smallmouth Bass is river-only ("In rivers, ...") because no agency source on lake wintering was found.
  - Channel Catfish mentions ice-out (fish moving to mudflats), but it does not frame catfish as an ice target. Warm-water discharges were left out of every cold_water entry because no species-specific agency source supported them.
  - The seo-writer read the pages through WebFetch summaries. Per S2F-086's Judge line, a person must check each sentence against the raw pages before `winter_species_content` goes to `on`.
- Review round 1 answers:
  1. Finding 1 (no e2e for criterion 4): added `e2e/pages.spec.ts` "a cold-water species page shows its winter section". Opens `/fish/largemouth-bass`; when booted locally it requires the section; when present it asserts exactly one `section#winter`, the level-2 heading "In winter and cold water", no "In winter and through the ice" heading, a first paragraph mentioning largemouth, and the ice notice; when absent (flag off for guests in production) it asserts no `#winter`, no notice and no heading. Red on 0794144 data, green on head (above). No seed or route change needed (Largemouth Bass is in `e2e/ci_seed.rb`; `/fish/:slug` already covered).
  - Optional (Lake Trout Maine URL): dropped `maine.gov/.../winter-ice-fishing-tips-targeting-specific-species` from Lake Trout `sources`; MN DNR backs every sentence. No sentence changed.
  - Optional (catfish "under 60 F" wording, Maine generic "sunfish"/"bass" sentences): not changed in copy; left for the raw-page check before `winter_species_content` goes `on`.
- Sentence-to-source map (from the seo-writer, tmp/winter_sources_map_088.md, not committed):
  All pages were read through WebFetch (summaries of the page, not raw HTML). Per S2F-086's Judge line, a person must match each sentence to the raw pages before the flag goes to `on`.
  Short names: MN-LT = dnr.state.mn.us/gofishing/ice-fishing-lake-trout.html; ME-SP = maine.gov/ifw/blogs/mdifw-blog/winter-ice-fishing-tips-targeting-specific-species; ME-WT = .../winter-fishing-tips; ME-BK = .../ice-fishing-brook-trout-central-and-southern-maine; MT = fwp.mt.gov/fish/ice-fishing; WI-PS = dnr.wisconsin.gov Species_pumpkinseed.pdf; OK = wildlifedepartment.com/fishing/winter-fishing-tips (state agency, but .com host); VA-1 = dwr.virginia.gov/blog/fishing-for-smallmouth-bass-during-the-coldest-months-of-the-year; VA-2 = .../tips-for-wintertime-river-smallmouths; VA-3 = .../top-lures-for-shallow-water-winter-fishing; WV = wvdnr.gov/winter-fishing-guide; IA = iowadnr.gov/Fishing/Catfish-Fishing-Tips.
  
  ### Pumpkinseed (ice)
  1. Cover, weed beds/brush/wood/rocks, adults in slightly deeper water near vegetation: WI-PS (habitat: cover, "adults move to slightly deeper water but stay near submerged vegetation"); ME-SP (woody debris, weed beds, rocks).
  2. Any depth, jig 5-20 ft, find bottom with sinker, bait 2-10 ft off bottom: ME-SP.
  3. Hit grubs early winter, less active mid to late winter: WI-PS (quote).
  4. Garden worms, small minnows, small jigs: WI-PS (garden worm, small artificial lures), ME-SP (live minnows or worms; jigging).
  Caveat: ME-SP says "sunfish" in its warmwater section and does not name pumpkinseed. WI-PS does not mention ice fishing.
  
  ### Lake Trout (ice)
  1. Open basins, suspended ciscoes/smelt; points, reefs, islands, bay entrances, slow-dropping shorelines next to deep water: MN-LT.
  2. Start 30-40 ft, out to 90-100 ft or deeper on very deep lakes: MN-LT.
  3. Silver/white spoons, blade baits, tubes tipped with sucker/chub/minnow; whole water column; bites on the drop: MN-LT.
  4. Tip-up with live sucker/shiner on drop-off; hard mouths, set firmly: MN-LT.
  Early vs late ice: not covered by any source read; left out.
  
  ### Rainbow Trout (ice)
  1. Large flats/shorelines, soft sandy bottoms, 4-8 ft; target water under 15 ft near/on bottom: ME-SP.
  2. Jigging far more effective than traps; jigs/Swedish pimples tipped with wax worms/maggots/mealworms: ME-SP (jigging, wax worms, mealworms); MT (Swedish pimples, maggots, wax worms; Browns Lake/Holter).
  3. Live minnows and worms: ME-SP, ME-WT.
  4. Near shore or out in the middle: ME-WT.
  Early vs late ice: only MT's single-lake remark (Browns Lake), not generalised; left out.
  
  ### Brook Trout (ice)
  1. Close to shore, pebbly floors with some cover, 4-12 ft, sometimes shallower: ME-WT (4-12 ft, pebbly floors); ME-SP (4-12 ft, some under 5 ft); ME-BK (1-4 ft).
  2. Worms, nightcrawlers, small minnows on tip-up or jig; keep bait small, big shiners get picked at: ME-BK (worms, nightcrawlers, small minnows); ME-SP (small bait, big shiners picked at).
  3. Small jigs on light line, tipped with worm or maggots, bare lure also works: ME-BK (small jigs, light line, bait optional, bare lure); MT (jigs tipped with maggots/earthworm).
  4. Cut more holes, try other spots along shoreline/structure: ME-BK; ME-SP (shoreline or structure).
  Early vs late ice: not covered; left out.
  
  ### Largemouth Bass (cold_water)
  1. Deeper structure: ledges around main creek channels, humps in main lake; also near shore around rocks/holes/debris: OK (ledges, humps); ME-WT (humps in deeper water, or near shore with big rocks, holes, natural debris; page says "bass", not specifically largemouth).
  2. Large natural-colored soft plastics (worms, tubes, creatures), worked slowly, hold on: OK.
  3. After a few warm days baitfish move into shallow coves/flats; slow-twitched swimbaits or jerkbaits: OK ("on a few warm days, bait may move into shallow coves and flats"); WV (warm days after warm spell, wintering largemouth).
  4. Small jerkbaits and jig and pigs in shallow water: VA-3.
  Warm discharges: no bass-specific agency support found; left out.
  
  ### Smallmouth Bass (cold_water)
  1. Rivers; deep slow pools, below ledges/shelves, bends, middle to tail-out of long pool, boulders: VA-1 (shelves, bends, middle to tail-out); VA-2 (ledges in deeper pools); WV ("deep, slow-moving pools near moderate to large boulders").
  2. Lethargic, tight to bottom, fish low and slow, bait close to their face: VA-1.
  3. Swimbait on light jig head, tube/Ned rig, jig and pig, suspended jerkbait at ledge: VA-1 (swimbait on 1/8 oz jig head, Ned/tube, jig and pig); VA-2 (jig and pigs, tubes, suspended jerk baits at ledges).
  4. Warmest part of afternoon after three or four days of warming: VA-1.
  Caveat: all river advice, from Virginia (WV for pools). No lake wintering source found, so the entry says "In rivers".
  
  ### Channel Catfish (cold_water)
  1. Deepest river holes in late fall to overwinter; reservoirs: slow deep wintering holes on big flats and sharp turns in channel: IA (rivers); OK (wintering holes).
  2. Feeding picks up at about 40 F; around ice-out, shallow warmer mudflats, windblown shorelines, winter-killed shad: IA.
  3. Cut bait, dead minnows, fish pieces; slip sinker near bottom, lightest sinker; stronger smell better: IA (cut bait/dead minnows, slip sinker rig, lightest sinker, odor "the stronger the better" is for half-rotten fish under 60 F).
  4. Circle hook, don't set, reel slowly: IA.
  
  ### Species left out
  None.

## Review
History: round 1 (2026-12-18, head 4372ec5): changes, 1 finding (below).

Verdict: changes

Reviewed `git diff 4c8d215fd1b2c93400e98dbb2bc52a7fa73d314e 4372ec5ce98942357bc81609834b3204c8162be2` (merge-base = main 4c8d215; no catch-up merge, so no diff-identity check). Three files: `db/data/fish_winter.yml`, `spec/services/winter_species_notes_spec.rb`, `spec/requests/fish_spec.rb`. No app, lib, config, flag, app map, `.github/`, `script/ci/` or `bin/ci-*` change. `CI gate` on 4372ec5: completed / success (check-runs API). History: 0794144 (specs only) then 4372ec5 (YAML only), so red came first for the four tests in `Red first:`.

What holds:
- Criterion 1: seven entries with the right settings; expected list = 5 S2F-086 species + 7, matching this card (none left out). The new "files the trouts and pumpkinseed under ice ..." example fails without the data (nil settings) and stops a bass or catfish from being filed under `ice`.
- Criteria 2 and 3: the existing S2F-086 examples run over every entry in the committed file, so the new entries are checked by them (catalog name, 3 or 4 sentences, 200 to 700 characters, https .gov/.edu/.us source, no safety or thickness wording). Every entry has a .gov source; ODWC (`wildlifedepartment.com`) is a state agency page, which the Design decisions allow, and is never the only source.
- Criterion 4 (integration): both request specs render the committed YAML through the real loader, flag and view, no stub, and fail without the entries.
- S2F-086 Judge: copy rule: early vs late ice appears only in Pumpkinseed ("grubs early ... less active mid to late winter", WI-PS) and Channel Catfish (ice-out, IA), both backed by a cited source per the map; Lake, Rainbow and Brook Trout leave it out instead of inferring it. Cold-water entries are not framed as ice targets (catfish mentions ice-out as a seasonal marker only), and warm-water discharges are left out for lack of a species-specific source. The new copy does not contradict the species `description`s in `fish_species.yml`. The raw-page sentence check is deferred to before `winter_species_content` reaches `on`, as the judge ruled; it is not part of this verdict.

Findings:
1. `e2e/pages.spec.ts` (no change in the diff): criterion 4 is something a visitor sees in a browser (a new "In winter and cold water" heading on `/fish/largemouth-bass`), and the `cold_water` heading has never been rendered by any Playwright test (S2F-086's e2e only opens `/fish/walleye`, the ice heading; its review deferred cold-water end-to-end cover to this card). `## Dev` says "e2e: none added" because the card is copy only, but the developer rule (step 2: "If a criterion has no e2e ... `Verify:` and one applies, add it") and review check 11 require one. Largemouth Bass is already in `e2e/ci_seed.rb` and in production's catalog, so no seed change is needed. Done looks like: a read-only test in `e2e/pages.spec.ts` that opens `/fish/largemouth-bass` and, using the same `bootedLocally` pattern as "a species page shows its winter section" (strict in CI where the flag is on, asserting nothing leaks when the flag is off for guests in production), asserts exactly one `section#winter`, its level-2 heading "In winter and cold water", a first paragraph mentioning largemouth, and the ice notice; `bin/e2e e2e/pages.spec.ts -g "<name>"` green, recorded in `## Dev`, plus a `Red first:` line from running it on 0794144 (data absent).

Review-only principles: 1 ok (copy has no coordinates, places or user data; source URLs are not rendered, per the existing S2F-086 request spec) · 2 n/a (no new code feeding a signed-out surface) · 3 n/a (no disabled checks) · 4 n/a (no AzureService call) · 5 n/a (no form) · 6 n/a (no feed code) · 7 n/a (no admin query) · 8 n/a (no backfill or migration) · 9 ok (each new test fails without the YAML; no stub of the loader, flag or view) · 10 n/a (static species copy, not user content) · 11 n/a (no new UI; the section's layout is S2F-086's) · 12 ok (commit messages and code name no person or account; the PR body's "Requested by" header is the platform's attribution block, not authored text)

Optional:
- `db/data/fish_winter.yml` Lake Trout cites the Maine "targeting specific species" page, but the sentence map backs every Lake Trout sentence with MN-LT alone. Either map a sentence to it or drop the URL (the same tidy-up the judge asked of Black Crappie in S2F-086), so the raw-page check before `on` does not chase a source nothing relies on.
- Channel Catfish "the stronger the smell, the better in cold water": the map says IA's line is about half-rotten fish in water under 60 F. "Under about 60 degrees" would match the source more closely; worth confirming in the raw-page check.
- Pumpkinseed sentences 1, 2 and 4 and Largemouth's near-shore clause rest partly on Maine's generic "sunfish"/"bass" wording (disclosed in `## Dev`); flag these sentences for the raw-page check before `on`.
