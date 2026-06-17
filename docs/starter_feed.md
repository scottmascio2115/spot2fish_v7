# Starter Feed — seeding & keeping content fresh

The **starter feed** is the curated, official content a brand-new user sees on Discover
and (via auto-follow) in their feed: a cast of named "house angler" personas posting
fishing reports, tips, real YouTube videos, and real public fishing spots.

It is **idempotent** — every seeded row is keyed by a stable `seed_key`, so you can re-run
the backfill as often as you like without creating duplicates. That's the mechanism that
keeps content from going stale: edit the source data, re-run, and existing rows are updated
in place while new ones are added.

## Where the content lives

All source data is plain YAML under `db/data/starter_feed/`:

| File           | What it drives                                                        |
| -------------- | --------------------------------------------------------------------- |
| `accounts.yml` | The official personas (email, display name, bio, `youtube_query`)     |
| `content.yml`  | Post text pools (species, locations, baits, report/tip templates, attribution links) |
| `videos.yml`   | Cached real fishing YouTube videos (regenerated from the API)         |
| `spots.yml`    | Real public fishing spots, each owned by a persona                    |

The seeding logic is `lib/starter_feed/backfill.rb` (+ `spot_seeder.rb`), and video fetching
is `lib/starter_feed/youtube_fetcher.rb`.

## The two rake tasks

```bash
# 1. (Optional) Refresh the YouTube video cache from the live API.
#    Pulls fresh, embeddable, safe-search videos for each persona's youtube_query
#    and rewrites db/data/starter_feed/videos.yml. Requires an API key.
YOUTUBE_API_KEY=… bundle exec rake starter_feed:fetch_videos

# 2. Seed / re-seed accounts, posts, and spots from the YAML files (idempotent).
#    COUNT controls how many posts to generate (default 2000).
bundle exec rake starter_feed:backfill
bundle exec rake starter_feed:backfill COUNT=500
```

`backfill` reads `videos.yml` from disk — it never calls the API itself, so it stays fast,
reproducible, and runnable in any environment (including offline / no key). Run
`fetch_videos` only when you want new videos.

## How to refresh each kind of content

### Posts (reports & tips)
Edit the pools in `content.yml` — add species, locations, baits, or new `reports`/`tips`
templates. Report templates use `%<species>s`, `%<location>s`, `%<bait>s`, and
`%<bait_cap>s` placeholders. Then:

```bash
bundle exec rake starter_feed:backfill
```

Because post bodies are generated from a seeded RNG keyed to each post's index, re-running
re-composes existing posts from the new pools (same `seed_key`, updated body). To grow the
feed, just raise `COUNT`.

### Videos
Three ways to keep them current:

- **From trusted personalities (recommended):** curate `personalities.yml` and/or
  `top_fishing_channels.yml` with the fishing creators you trust, then run
  `starter_feed:fetch_videos` to rewrite `videos.yml`, and `starter_feed:backfill` to attach
  the new set to posts (see below). `fetch_videos` reads both files and merges them.
- **By keyword:** if both channel files are empty, `fetch_videos` falls back to a keyword
  search of each persona's `youtube_query` in `accounts.yml` — adjust those to steer topics.
- **By hand:** edit `videos.yml` directly. Each entry needs `url` (a canonical
  `https://www.youtube.com/watch?v=…` watch URL), and optionally `title`, `channel`, and
  `link_image_url` (thumbnail). YouTube links embed automatically — no unfurl step.

> Re-running `fetch_videos` **overwrites** `videos.yml` and stamps it with the generation
> date. Commit the regenerated file so seeding stays reproducible across environments.

#### Trusted personalities (`personalities.yml`)

The most reliable way to keep seeded videos fishing-related is to pull them straight from
creators you trust, rather than searching all of YouTube. List those channels in
`db/data/starter_feed/personalities.yml`:

```yaml
- name: Salt Strong          # a label for your reference
  handle: "@SaltStrong"      # the @… from the channel's URL
```

`fetch_videos` resolves each handle to its channel ID and pulls a **mix** of that channel's
latest uploads (`order=date`) and most popular videos (`order=viewCount`):

```bash
YOUTUBE_API_KEY=… bundle exec rake starter_feed:fetch_videos
```

Notes:
- Use the channel **handle** (the `@name` in `youtube.com/@name`), which can differ from the
  display name. A handle that can't be resolved is logged and skipped — it never breaks the run,
  but verify your handles so you actually get that creator's videos.
- An empty/absent file falls back to keyword search (above).

#### Bulk channel list (`top_fishing_channels.yml`)

`db/data/starter_feed/top_fishing_channels.yml` is a larger pool of creators (originally
scraped from Feedspot's fishing-channel ranking) that `fetch_videos` reads **in addition to**
`personalities.yml`. Its entries identify channels by **`channel_id`** (the `UC…` id) instead
of a handle:

```yaml
- name: BlacktipH                       # a label for your reference
  channel_id: UCL0L7RQ8mrO10OLRlWPoq6A  # the UC… id (used as-is, no API resolution)
```

A `UC…` id is used directly (one fewer API call and immune to handle changes); an entry may
still use `handle:` instead, which is resolved like `personalities.yml`. Curate freely — add or
remove channels to taste. Note: ~75 channels × 2 orderings is a sizable chunk of the daily
YouTube Data API search quota, so run `fetch_videos` deliberately.

#### Extra safeguards (always on)

1. **Keyword relevance filter.** Every result is dropped unless its title/description matches
   `YoutubeFetcher::FISHING_TERMS` (fishing/angler/bass/trout/tackle/etc.) — a safety net even
   for trusted channels. Add terms there if a fishery is missed.
2. **Query constraints.** All requests use `safeSearch=strict` and `relevanceLanguage=en`.
3. **Human review.** Because `videos.yml` is committed, scan it (titles/channels) before
   committing — the final gate to delete anything that still looks off.

### Spots
Edit `spots.yml` — add/remove entries. Each needs `name`, `lat`, `long`, and an
`owner_email` that matches a persona in `accounts.yml`; `city`, `state`, `country`,
`saltwater`/`freshwater`, and `strategy` are optional but recommended. Use real, publicly
accessible access points (piers, jetties, public ramps) — public-spot coordinates are
rounded for non-owners by `Spot#display_lat/long`, so don't seed private honey holes. Then:

```bash
bundle exec rake starter_feed:backfill
```

Spots are keyed by `starter-spot-<index>` (their order in the file), so editing a row updates
that spot in place; appending rows adds new ones.

### Personas (accounts)
Edit `accounts.yml`. `email` is the stable identity key — changing the display name or bio of
an existing email updates that account; adding a new email creates a new official persona
(auto-followed by new signups). New accounts get a random password and are flagged `official`.

> **Removing a persona:** deleting it from `accounts.yml` does **not** delete the existing
> user — the backfill never removes accounts. To retire one, un-flag it manually
> (`User.find_by(email: …).update!(official: false)`) or delete the user and its content.

## Keeping it fresh on a schedule

A simple recurring job keeps videos current and timestamps rolling (post `created_at`s are
spread across the trailing 365 days, so a periodic re-run keeps the feed looking active):

```bash
# e.g. monthly, via cron / scheduled task
YOUTUBE_API_KEY=… bundle exec rake starter_feed:fetch_videos
bundle exec rake starter_feed:backfill
```

## Guarantees

- **Idempotent:** safe to run repeatedly; rows are upserted by `seed_key` / `email`.
- **Honest engagement:** seeded likes are only official→official; no fabricated real-user activity.
- **Offline-safe seeding:** `backfill` depends only on the committed YAML, never a live API.
