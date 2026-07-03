---
name: starter-feed
description: Edit or refresh the seeded starter-feed content (house personas, posts, YouTube videos, public spots, avatars). Use when changing db/data/starter_feed/ or running starter_feed rake tasks.
---

# Starter feed — curated house content

Official personas posting reports/tips/videos/spots that new users see on Discover and (via auto-follow) their feed. Full doc: `docs/starter_feed.md`. Source data is YAML in `db/data/starter_feed/` (`accounts.yml`, `content.yml`, `videos.yml`, `spots.yml`, `avatars/*.png`, plus `personalities.yml` / `top_fishing_channels.yml` channel lists); logic in `lib/starter_feed/`.

```bash
bundle exec rake starter_feed:backfill              # (re)seed accounts/posts/spots — idempotent, offline-safe
bundle exec rake starter_feed:backfill COUNT=500    # control post volume (default 2000)
YOUTUBE_API_KEY=… bundle exec rake starter_feed:fetch_videos   # rewrite videos.yml from the API
bundle exec rake starter_feed:fetch_avatars         # DiceBear persona PNGs (FORCE=1 to regen all)
```

## Invariants — keep these true

- **Idempotent by `seed_key` / `email`.** Rows are upserted; re-runs update in place, never duplicate. `spots.yml` is keyed by index (`starter-spot-<n>`) — **reorder = rewrite; append, don't insert.**
- **`backfill` never calls an external API** — it reads only committed files, so seeding works offline/keyless. Keep API calls in the `fetch_*` tasks.
- **Honest engagement:** seeded likes are official→official only. Never fabricate real-user activity.
- Avatars attach only if the persona has none — a hand-set avatar is never clobbered.
- Deleting a persona from `accounts.yml` does **not** delete the user; retire manually (`update!(official: false)` or delete user + content).

## Content edits

- **Posts:** edit pools/templates in `content.yml` (placeholders `%<species>s`, `%<location>s`, `%<bait>s`, `%<bait_cap>s`), then `backfill` — seeded RNG re-composes existing posts from the new pools.
- **Videos:** prefer trusted channels (`personalities.yml` by `@handle`, `top_fishing_channels.yml` by `UC…` channel_id); keyword fallback uses each persona's `youtube_query`. `fetch_videos` **overwrites** `videos.yml` — commit the result, and **eyeball titles/channels before committing** (the human-review gate). The `FISHING_TERMS` relevance filter + `safeSearch=strict` are safety nets, not substitutes. Mind the YouTube API quota (~75 channels × 2 orderings is a big chunk).
- **Spots:** real public access points only (piers, jetties, ramps) — non-owners see rounded coords, so never seed private honey holes. Needs `name`, `lat`, `long`, `owner_email` matching a persona.

Post `created_at`s spread across the trailing 365 days — a periodic `fetch_videos` + `backfill` keeps the feed looking active.
