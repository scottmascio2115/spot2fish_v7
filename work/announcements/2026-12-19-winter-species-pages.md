---
source: flag:winter_species_content
link: https://www.spot2fish.com/fish/yellow-perch#winter
link_title: Yellow perch in winter and through the ice | Spot2Fish
link_description: Where yellow perch hold in cold water, early versus late ice, and the baits that usually work.
status: posted
urn: urn:li:share:7540157038870372352
approved_by: scott
---

# Winter and ice notes on public species pages

## Post

Found a school of perch under the ice, but only the small ones are biting? Move. Bigger fish tend to school with their own size.

That is one of the notes on the new winter section of the Spot2Fish species pages. Each ice-relevant freshwater species now has a short, hand-written "In winter and through the ice" section: where it holds in cold water, early versus late ice, and the baits and presentations anglers usually reach for.

I added it because winter is when northern anglers do their planning and their fishing in the same week, and most fish pages go quiet from December to March. You do not need an account to read it.

Spot2Fish does not report or judge ice conditions. Each page says so and points you to your state fish and wildlife agency before you go out.

Yellow perch is a good one to start with, linked below.

If you fish hard water, which species should I add next?

#fishing #icefishing #angling #buildinpublic

## Image suggestion (optional)

Screenshot of the "In winter and through the ice" section on the public Yellow Perch species page, signed out. It is hand-written catalog copy, so no user content appears.

## Notes for Scott

- Source: flag winter_species_content, on for everyone 2026-12-19 (docs/feature_flags.yml; anonymous visitors see the section). Card S2F-086 was not found in work/cards/; the idea is I-052 Slice 1 in work/ideas.md.
- Section name, heading, early versus late ice, bait and "move if only small perch bite" come from db/data/fish_winter.yml (Yellow Perch entry) and app/views/fish/_winter.html.erb. The no-ice-judging notice is quoted from that view.
- Link: /fish/:slug is a public route (config/routes.rb); the slug is the parameterized species name (Fish#slug), so Yellow Perch is yellow-perch. The `#winter` anchor is the section id. Not fetched live.
- The post body has no literal "[link]" because bin/linkedin-post attaches the front-matter link as the article card.
- No numbers, locations or user data used. Privacy check: passed.
