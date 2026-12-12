---
name: spot-privacy
description: Location-privacy invariants for spots ("honey holes" stay fuzzy for non-owners). Use when rendering spot coordinates/maps, adding public or crawlable surfaces, or accepting a spot_id from params.
---

# Spot privacy — never leak a honey hole

A spot's exact coordinates are the user's secret. Every surface that shows a spot to someone other than the owner must go through the fuzzing layer.

## The rules

1. **Always render `Spot#display_lat(viewer)` / `display_long(viewer)`, never raw `lat`/`long`.** Exact coords only for the owner or a `SpotShare` recipient (`exact_location_for?`); everyone else gets coords rounded to `APPROX_LOCATION_PRECISION` (0.01° ≈ 0.7 mi). This applies to map pins, JSON payloads, data attributes, meta tags — anything that leaves the server.
2. **Anonymous/crawlable surfaces derive every query from `Spot.publicly_listed`** — public visibility, not under review, not smoke-test-owned, not soft-deleted. `PublicSpotsController`, the sitemap, and SEO helpers already do; new public surfaces must too. Never hand-roll `where(visibility: :public_spot)`.
3. **Never trust a `spot_id` from params.** Pattern in `CatchesController#catch_params`: an id the current user doesn't own is nulled out before assignment (`current_user.spots.exists?(id: …)`). Any new association accepting a spot id needs the same ownership check.
4. **Human-readable location is region-level only.** `Spot#location_label` (city/state) and the reverse-geocoded `city`/`state`/`country` columns (`GeocodeSpotJob`, Nominatim) are deliberately coarse — safe to show anywhere. Don't add street-level geocoding fields to shared views.

5. **A photo must not carry the place it was taken.** Phones write GPS into every picture, and photos are served as stored. `accepts_image` (`UploadedImage`, used by `Post#photo`, `Catch#photo`, `User#avatar`) runs each upload through `PhotoLocationScrubber` before Active Storage reads it. Any new attachment that members upload and others can see needs `accepts_image` too. Files stored before this: `rake photos:scrub_locations`.

## Visibility model

`enum :visibility` — `private_spot: 0`, `shared: 1`, `public_spot: 2` (names dodge Ruby keywords). Sharing is `SpotShare` rows (`shared_users`). Reporting auto-hides via `Reportable` (`not_under_review`).

## When changing this area

- Grep for raw `spot.lat` / `spot.long` in views/serializers after any map or card change — that's the classic leak.
- Specs asserting rounding and `publicly_listed` scoping exist for a reason; extend them for new surfaces rather than loosening.
- Seeded starter-feed spots must be genuinely public access points (piers, ramps) — see `docs/starter_feed.md`.
