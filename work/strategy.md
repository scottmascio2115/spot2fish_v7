# Product strategy (Scott owns this file)

The product judge decides which ideas get built by scoring them against this
page. It is a first draft written from the repo and past decisions: **edit it
freely**; the judge re-reads it every loop and it outranks the judge's taste.

## Who it's for

Recreational anglers who fish the same handful of waters often, want to
remember what worked, and want a small crew to share it with without
broadcasting their best spots.

## Current priorities (highest first)

1. **Reliability and trust.** Fix P1/P2 errors from triage before new features.
   Spot privacy is non-negotiable: exact "honey hole" coordinates never reach
   anyone but the owner.
2. **The day-on-the-water loop.** Faster spot saving and catch logging (one hand,
   wet hands, weak signal), and useful conditions at a spot.
3. **Retention through the crew.** Reasons to come back between trips: the
   Fishing Crew feed, comments, trophies, friendly comparison.
4. **Growth through public pages.** SEO pages for species and public access
   points, built only on `Spot.publicly_listed`.

## Never (always `dropped` or `needs-scott`)

- Showing or exporting exact coordinates of a private spot to anyone but its owner.
- Raising Skipper's prompt caps or adding paid AI/API usage without Scott.
- Paid third-party APIs, ads, selling or sharing user data.
- Anything that needs App Store review to ship (the judge may card it, Scott ships it).
- Social features that make it easier to find or contact a specific angler who
  hasn't opted in, or that weaken blocks.

## Taste

- Small slices that ship this week beat big visions.
- Material 3, the existing look; no new UI frameworks.
- Prefer free, keyless data sources (as with OSM tiles and Nominatim).
