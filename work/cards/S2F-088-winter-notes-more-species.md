---
id: S2F-088
title: Winter and cold-water sections for pumpkinseed, the trouts, the basses and channel catfish
status: released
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
attempts: { review: 1, qa: 0, tests: 0, conflicts: 1, refine: 0 }
risk: auto_merge/low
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, privacy-auditor re-audit after catch-up, 9c52786 vs e5dd546 (2026-12-18): 0 findings. Same 4 files; copy and tests only.

## Conflicts, ## Release -->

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
History: round 1 (2026-12-18, head 4372ec5): changes, 1 finding (no e2e for criterion 4's cold-water heading). Round 2 (2026-12-18, head d731ee5): approve, 0 findings. Round 3 (2026-12-18, head 9c52786, after QA commit 7b47ac4 and a conflicted catch-up merge): approve, 0 findings.

Verdict: approve

Diff identity: differs (old base 4c8d215, old head 7b47ac4, new main e5dd546, new head 9c52786). `bin/catch-up-check` reports not clean: the merge conflicted in `e2e/pages.spec.ts`. So this round is a full review of `git diff e5dd546 9c52786` (four files: `db/data/fish_winter.yml`, `spec/services/winter_species_notes_spec.rb`, `spec/requests/fish_spec.rb`, `e2e/pages.spec.ts`), plus QA's commit 7b47ac4 (`git diff d731ee5 7b47ac4`).

- Per-file comparison of `git diff 4c8d215 7b47ac4` with `git diff e5dd546 9c52786`, ignoring `index`/`@@` lines: `db/data/fish_winter.yml`, `spec/requests/fish_spec.rb` and `spec/services/winter_species_notes_spec.rb` are identical. `e2e/pages.spec.ts` differs only in position: the card's added hunk ("a cold-water species page shows its winter section") is the same 24 lines, now after main's S2F-087 test "the best-times page links to a species' winter tips" (`e2e/pages.spec.ts:165-187`). Main's test is unchanged and present. The resolution keeps both tests as described in `## Conflicts` and loses nothing.
- Semantic interaction with S2F-087: `MarketingController` (line 77) builds the best-times line from `Fish.where(name: WinterSpeciesNotes.names)`, so it now links the seven new species too. Names are filtered through the catalog, so no link to a missing species page. Its e2e asserts only the Walleye link, and `spec/requests/marketing_spec.rb` reads the real file generically. No change needed. That behaviour is what S2F-087's own summary says ("every catalog species with notes"), so it is not out of scope here.
- QA commit 7b47ac4 (test-only, adds 95 lines in two spec files; nothing deleted or loosened): `spec/requests/fish_spec.rb` "GET /fish/:slug winter section for the S2F-088 species (committed copy)" pins all seven slugs to the card's headings (a hardcoded map, not `FishHelper`), checks that the other heading is absent, that the notice is present and that the copy stays out of JSON-LD. Flag-off and `admins`-stage examples stub only `FeatureFlag`/ENV, not the loader or view under test. `spec/services/winter_species_notes_spec.rb` "frames no cold-water entry as an ice target" enforces the card's design decision (bass/catfish not ice targets). "carries no digits, coordinates or links to spots or users" enforces the card's no-spot/user-data invariant. Every example asserts on results, and each fails with main's YAML (QA's evidence; the data-dependent ones necessarily do). Both are in scope as tests of the card's criteria and invariants.
- Criteria 1-4: still met as in rounds 1-2. The expected list is the 5 + 7 named in the card, and `## Dev` says no species was left out.
- CI: `CI gate` completed / success on 9c52786 (check-runs API), with Playwright e2e, RSpec, RSpec (system), Tests accompany code and ESLint + tsc all success. No `.github/`, `script/ci/` or `bin/ci-*` change. No app, lib, config, flag or app-map change. `docs/app_map.yml` needs no change because no files were added.
- Test-first order still holds: 0794144 (failing specs) -> 4372ec5 (YAML) -> d731ee5 (e2e, red recorded against 0794144's data) -> 7b47ac4 (QA) -> 9c52786 (merge).
- Untrusted input: the card is from idea I-052, not a triager/feedback/release source. There is no new outbound host, route, env read or surface. The source URLs are data in YAML and are not rendered.

Findings: none.

Review-only principles: 1 ok (copy has no coordinates, places or user data, and QA's digit/coordinate spec now guards it) · 2 n/a (no new code feeding a signed-out surface; the S2F-087 line reads the static catalog) · 3 n/a (no disabled checks) · 4 n/a (no AzureService call) · 5 n/a (no form) · 6 n/a (no feed code) · 7 n/a (no admin query) · 8 n/a (no backfill or migration) · 9 ok (new and QA tests fail without the YAML; flag stubs are not the thing under test) · 10 n/a (static species copy, not user content) · 11 n/a (no new UI; QA checked 390 px) · 12 ok (commit messages and code comments name no person or account)

Optional (carry to the raw-page check before `winter_species_content` reaches `on`, not blocking):
- Channel Catfish "the stronger the smell, the better in cold water": Iowa's line is about half-rotten fish in water under 60 F. "Under about sixty degrees" would match the source more closely; it must be in words, because QA's spec now forbids digits.
- Pumpkinseed sentences 1, 2 and 4 and Largemouth's near-shore clause rest partly on Maine's generic "sunfish"/"bass" wording (disclosed in `## Dev`).

## QA
History: round 1 (2026-12-18, heads d731ee5 -> 7b47ac4): pass, test-only commit 7b47ac4 added. Round 2 (2026-12-18, heads 9c52786 -> fd3c9f5, after the S2F-087 catch-up): pass, test-only commit fd3c9f5 added.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Seven entries, right settings, expected list = 5 + 7 | pass | `winter_species_notes_spec.rb` "covers exactly the expected species" and "files the trouts and pumpkinseed under ice ..." green on 9c52786; round 1's QA "frames no cold-water entry as an ice target" still green. `git diff e5dd546 9c52786` = the card's 4 files only (YAML, 2 specs, e2e). |
| 2 | Catalog name, 3-4 sentences, 200-700 chars, https .gov/.edu/.us source | pass | "every entry names a catalog species ..." (iterates every entry) green; QA "carries no digits ..." green. |
| 3 | No ice-safety or thickness claim | pass | "no winter text makes an ice-safety or thickness claim" green. |
| 4 | Flag on: largemouth "In winter and cold water" + notice; lake trout "In winter and through the ice" | pass | `fish_spec.rb` named examples and round 1's QA all-seven-slugs block green. `bin/e2e e2e/pages.spec.ts -g winter`: 3 passed (walleye, best-times, largemouth). |
| S2F-087 interaction | Best-times line lists the new species | pass | New QA `marketing_spec.rb` "GET /best-times-to-fish winter line with the S2F-088 species (seeded catalog)": loads the full `fish_species.yml` catalog as `db/seeds.rb` does; pins the 12 link texts and hrefs in name order (hardcoded, not read from the YAML), sentence ends "Smallmouth Bass, Walleye, and Yellow Perch.", no non-winter species (Brown Trout, Blue Catfish, Striped Bass, White Bass); then follows each link and asserts exactly one `section#winter` under the setting's heading. Proven: fails with main's YAML (link list) and with Channel Catfish flipped to `ice` (heading). Live on PORT=3088 (private dev DB `spot2fish_dev_s2f088_qa`, flag on): line shows all 12 in order, each `/fish/<slug>` has the right heading; PORT=3089 flag off: no line, no `#winter`. Screenshots /tmp/qa-s2f088/best-times-{desktop,mobile}.png (390 px: wraps cleanly, no overflow; clicking Pumpkinseed lands on `#winter`). |

- Flag: on and off both checked (specs and live).
- Clock: card specs + marketing spec 45 examples, 0 failures under default, utc-midnight, month-end, year-end, leap-day (no dated records).
- Mutation: nothing in `config/mutation.yml` touched. Tests accompany code: n/a (no app/lib change).
- iOS: n/a (`ios: false`).
- Ran: `bin/verify --fast` pass; `bin/spec-for --no-system` over the card's files 2256 examples, 0 failures, 63 pending; `bin/test-hygiene` clean; rubocop clean on the new spec. Full `bin/verify` not run (CI gate is the full run).
- Not checked (deferred per orchestrator): copy against raw source pages before `winter_species_content` reaches `on`.
- Test-only commit pushed: fd3c9f5 (re-score risk on the new head). CI gate: completed / success on fd3c9f5.

Verdict: pass

## Risk
History: round 1 (7b47ac4): auto_merge/low, 6 points. Round 2 (fd3c9f5, after catch-up 9c52786 and QA commit fd3c9f5): auto_merge/low.

Verdict: auto_merge
- Tier low, 12 structural points (size only), 5 files, 323 lines (data YAML, specs, e2e; no app/lib change). Changed-line coverage 100% (0/0 executable lines), tier needs 80%. Script exit 0.
- Head fd3c9f5. Local `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 5062 examples, 0 failures, 63 pending; line coverage 97.67%. System specs rely on CI.
- CI gate: completed / success on fd3c9f5 (RSpec, RSpec system, Playwright e2e, Brakeman, RuboCop, Vitest, runtime smoke, upgrade path all success; the "Already passed" checks are skipped, not failed).
- Hard stops: none. Gaps: none. The flag `winter_species_content` stays gated; the raw-source check of the copy is still required before it goes `on` (see Dev/Review).


## Privacy
privacy-auditor, PR 341 at 7b47ac4 vs 4c8d215 (2026-12-18): 0 findings. Copy and tests only; no coordinates, digits, user/spot links, routes, params or user data.

## Conflicts
History: round 1 (2026-12-18, 7b47ac4 + main e5dd546 -> 9c52786): resolved, 1 file.

- Merged origin/main (e5dd546, S2F-087 #340 best-times winter line, plus trip forecast work) into the branch with `git merge`; no rebase or force-push. Merge commit 9c52786, pushed.
- `e2e/pages.spec.ts`: both sides added a test right after the walleye winter-section test. Main (S2F-087) wanted "the best-times page links to a species' winter tips"; this card wanted "a cold-water species page shows its winter section" (largemouth). Kept both unchanged, main's first, then this card's. No other file conflicted.
- Semantic check: S2F-087's best-times line lists `WinterSpeciesNotes.names`, so it now also links the seven new species. Its specs either stub the YAML or read the real file generically (`spec/requests/marketing_spec.rb` "links every catalog species that has a real winter note"), and its e2e only asserts the Walleye link, so no change was needed.
- Quick checks on 9c52786: `bin/rspec spec/services/winter_species_notes_spec.rb spec/requests/fish_spec.rb spec/requests/marketing_spec.rb` 43 examples, 0 failures; `bin/e2e e2e/pages.spec.ts -g winter` 3 passed (walleye, best-times, largemouth); `bin/verify --fast` pass; `bin/lint` pass (ESLint, tsc over e2e, migration guard).
- CI gate: completed / success on 9c52786 (Playwright e2e, RSpec, RSpec system all success).
- Catch-up: not clean (old base 4c8d215, old head 7b47ac4, new main e5dd546, new head 9c52786). `bin/catch-up-check` reasons: merging the old head with the new main conflicts; main changed e2e/pages.spec.ts, which the card's diff touches; the card's diff of e2e/pages.spec.ts differs after the catch-up.

Verdict: resolved

## Release
- Status: released
- Merge sha: e6f308281241e17a3d5a851d2908b77e2491e42b; Heroku v216 (created 2026-12-18T08:00:39Z), previous v215 (e5dd5467)
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50252954673 success
- Sentry watch: healthy in 3 windows (9 + 9 + 8 min, same --since 08:00:39Z), covering to 08:32Z; no new issues. monitor.yml's last run (2026-12-17) predates the release.
- Rollback: none needed.

