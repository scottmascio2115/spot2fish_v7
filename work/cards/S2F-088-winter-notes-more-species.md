---
id: S2F-088
title: Winter and cold-water sections for pumpkinseed, the trouts, the basses and channel catfish
status: approved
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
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
- Files: `db/data/fish_winter.yml`, `spec/services/winter_species_notes_spec.rb`, `spec/requests/fish_spec.rb`.
- Bass and catfish species pages: their existing `description` in `fish_species.yml` describes warm-water habits. The winter text should complement it, not contradict it.
- The best-times line (S2F-087) picks up new species automatically. Nothing needs to change there.
- Invariants: no spot, coordinate or user data in copy. No AI use.

## Log
- 2026-12-17 refiner: created from I-052 Slice 1
- 2026-12-17 judge: approve (gate 1 round 1); dev after S2F-086 merges

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
