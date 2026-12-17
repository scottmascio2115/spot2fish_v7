---
id: S2F-087
title: The best-times-to-fish page links to each species' winter tips
status: approved
idea: I-052
branch: card/S2F-087-best-times-winter-tips-line
depends_on: [S2F-086]
touches_schema: false
ios: false
flag: winter_species_content
hard_stop: []
overlaps: [S2F-086]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test, flag-rollout]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
`/best-times-to-fish` is a public solunar page that people read when they plan a trip, and in winter it says nothing about cold water. Idea I-052, Slice 1 asks for one line there that sends winter planners to the species winter sections built in S2F-086. This links our new cold-water content from a page that already gets search traffic.

## Acceptance criteria
1. With the flag on, a visitor on `/best-times-to-fish` sees a short "Fishing this winter?" line. It links, by species name, to `/fish/<slug>#winter` for every species that has an entry in `db/data/fish_winter.yml` and exists in the catalog, ordered by name. Following the Walleye link lands on the Walleye page's winter section.
   Verify: e2e: `e2e/pages.spec.ts` "the best-times page links to a species' winter tips" · integration: `spec/requests/marketing_spec.rb` "best-times page links each species with winter notes to its #winter section"
2. A winter entry whose species is not in the `fishes` table gets no link, so the page never points at a 404.
   Verify: integration: `spec/requests/marketing_spec.rb` "best-times page skips winter notes for species missing from the catalog"
3. When the flag is off, the line is absent and the page is otherwise unchanged. At the `admins` stage, a signed-in admin sees it and an anonymous visitor does not.
   Verify: integration: `spec/requests/marketing_spec.rb` "best-times page hides the winter line when winter_species_content is off" and "shows the winter line only to admins at the admins stage"
4. A response that shows the line to a visitor for whom anonymous visitors would not see it (an admin at the `admins` stage) is not sent `Cache-Control: public`. Anonymous responses keep today's `public, max-age` of 3 hours.
   Verify: integration: `spec/requests/public_pages_http_cache_spec.rb` "best-times page is not shared-cached when it shows the winter line to an admin only"
5. Building the links costs one query for the linked species, with no N+1.
   Verify: integration: the `marketing_spec.rb` examples above run under prosopite (no `allow_n_plus_one`)

## Design decisions
- **Placement and copy (fixed):** a `<p>` at the end of the "Understanding solunar fishing" section, before the FAQ list. The text is "Fishing this winter? Read our cold-water and ice tips for " followed by the species links, joined with `to_sentence`, and ending with a period. Each link's text is the species name, and its target is `fish_page_path(fish.slug, anchor: 'winter')`. The line makes no ice-condition claim and needs no ice notice, because each linked section carries it.
- **Data:** `MarketingController#best_times_to_fish` sets `@winter_fish = Fish.where(name: WinterSpeciesNotes.names).ordered` only when `winter_species_content?` is true (the helper from S2F-086). The view renders the line only if `@winter_fish` is present.
- **Caching:** call `cache_public 3.hours` unless the visitor sees the line while `FeatureFlag.enabled?(:winter_species_content, nil)` is false. In that case leave Rails' default private caching. The SOLUNAR_FAQS and FAQPage JSON-LD are unchanged.
- No new route and no change to `/fish` (index).
- Judge: no `docs/feature_flags.yml` edit in this PR; the registry entry (with this card's files) comes from S2F-086, so hard_stop stays [].

## Out of scope
- Winter content on `/fish` (index), state hubs or the FAQ page.
- The `/ice-fishing` hub (Slice 2, DEFERRED).
- Any change to the solunar outlook or `MoonPhase`.

## Notes for the developer
- Feature: `public_seo` in `docs/app_map.yml`. Do not edit `docs/feature_flags.yml` (Judge 2026-12-17: S2F-086's new entry already lists this card's files; editing an existing entry is gate_integrity). If either file is missing from the entry's `code`, stop and send the card back.
- Files: `app/controllers/marketing_controller.rb`, `app/views/marketing/best_times_to_fish.html.erb`.
- e2e: `pages.spec.ts` runs against production after deploy. Use the `bootedLocally` pattern from `e2e/features.spec.ts`: in CI the Walleye link must exist and land on a visible "In winter and through the ice" heading. When deployed and the line is absent (flag off), skip with a `test-off: flag off in this environment | tracking: never skipped in the CI e2e job` comment.
- In the test env an unset flag is on. Stub it off for criterion 3.
- Invariants: no spots are printed (spot privacy is untouched), N+1 (one `Fish` query), no Skipper or AI use, and public controllers already skip `ensure_eula!`.

## Log
- 2026-12-17 refiner: created from I-052 Slice 1
- 2026-12-17 judge: approve (gate 1 round 1); judge replaced the Notes instruction to edit the flag entry (would be gate_integrity) with the S2F-086 entry carrying these files; dev after S2F-086 merges

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
