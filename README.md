[![CI](https://github.com/scottmascio2115/spot2fish_v7/actions/workflows/ci.yml/badge.svg)](https://github.com/scottmascio2115/spot2fish_v7/actions/workflows/ci.yml)

## How to run specs

bundle exec rspec spec

## Starter-feed YouTube fetcher

`StarterFeed::YoutubeFetcher` (`lib/starter_feed/youtube_fetcher.rb`) pulls real,
embeddable fishing videos from the YouTube Data API for the starter feed. It needs a
`YOUTUBE_API_KEY` (a YouTube Data API v3 key).

### Via the rake task (the usual way)

Curate the trusted creators in `db/data/starter_feed/personalities.yml`:

```yaml
- name: Salt Strong          # label, for your reference
  handle: "@SaltStrong"      # the @… from the channel's URL
```

Then refresh the committed video cache (`db/data/starter_feed/videos.yml`) and re-seed:

```bash
YOUTUBE_API_KEY=… bundle exec rake starter_feed:fetch_videos
bundle exec rake starter_feed:backfill          # attaches videos to seeded posts
```

`fetch_videos` resolves each handle to its channel and pulls a mix of that channel's
latest uploads and most popular videos. A handle that can't be resolved is logged and
skipped. If `personalities.yml` is empty it falls back to keyword search of each
persona's `youtube_query` in `accounts.yml`.

### Via the class directly (console / scripts)

```ruby
# From trusted personalities (handles or { 'handle' => '@…' } hashes):
videos = StarterFeed::YoutubeFetcher.new(
  api_key: ENV['YOUTUBE_API_KEY'],
  personalities: ['@SaltStrong', '@TacticalBassin'],
  logger: ->(msg) { puts msg }            # optional progress logging
).run
# => [{ "url" => "https://www.youtube.com/watch?v=…", "title" => …,
#       "channel" => …, "link_image_url" => … }, …]

# No personalities → falls back to keyword search of accounts.yml youtube_query:
StarterFeed::YoutubeFetcher.new(api_key: ENV['YOUTUBE_API_KEY']).run

# Tune how many videos per channel/query (default 3):
StarterFeed::YoutubeFetcher.new(api_key: ENV['YOUTUBE_API_KEY'], per_channel: 5).run
```

Results are always filtered to fishing-related titles/descriptions
(`YoutubeFetcher::FISHING_TERMS`) and requested with `safeSearch=strict`. See
`docs/starter_feed.md` for the full seeding/refresh workflow.

### Refresh all system-generated content (accounts, posts, images, spots)

All "system" content is the **starter feed**: the official personas, their posts
(reports, tips, and shared videos), the video thumbnails, and the public fishing spots.
It is sourced from YAML in `db/data/starter_feed/` and (re)built idempotently — every row
is keyed by a stable `seed_key`/`email`, so re-running updates existing rows in place and
adds new ones.

> Note: the only **images** in system content are the YouTube video thumbnails
> (`link_image_url`), which are refreshed by `fetch_videos`. Posts and spots do not carry
> uploaded photos.

To refresh everything in one pass:

```bash
# 1. (optional) edit the source data first:
#    db/data/starter_feed/accounts.yml      personas (name, bio, youtube_query)
#    db/data/starter_feed/personalities.yml trusted YouTube channels
#    db/data/starter_feed/content.yml       post text pools (reports, tips, links)
#    db/data/starter_feed/spots.yml         public fishing spots

# 2. refresh videos + thumbnails from the trusted channels:
YOUTUBE_API_KEY=… bundle exec rake starter_feed:fetch_videos

# 3. rebuild accounts, posts, and spots (COUNT sets how many posts; default 2000):
bundle exec rake starter_feed:backfill
# bundle exec rake starter_feed:backfill COUNT=500
```

Commit the regenerated `db/data/starter_feed/videos.yml` so seeding stays reproducible.

#### Clean rebuild (drop stale seeded rows first)

`backfill` never deletes, so rows you removed from the YAML linger. For a from-scratch
rebuild, purge the seeded posts and spots first (this only touches `seed_key` rows — real
users' content is untouched), then re-seed:

```bash
bin/rails runner 'Post.where.not(seed_key: nil).destroy_all; Spot.where.not(seed_key: nil).destroy_all'
bundle exec rake starter_feed:backfill
```

To also retire a removed persona, un-flag it (`User.find_by(email: "…").update!(official: false)`)
or delete the user — see `docs/starter_feed.md`.

## Production environment variables (mail)

Both are optional — leaving them unset keeps the current behaviour.

| Variable | Default | Used for |
| --- | --- | --- |
| `APP_HOST` | `integration-spot2fish-61f44ccc9b1c.herokuapp.com` for generated URLs; `www.spot2fish.com` for the hand-written links in mailer views | Hostname in links sent by email: Devise reset/confirmation links and `*_url` helpers (`config.action_mailer.default_url_options` in `config/environments/production.rb`), and the call-to-action and unsubscribe links in mailer views (`config.x.mailer_site_url` in `config/application.rb`). Set it to the public hostname (no scheme) to point every emailed link at one host. |
| `SMTP_PASSWORD` | falls back to the legacy `password` variable | SMTP password for outgoing mail. Set `SMTP_PASSWORD` and then remove `password`; either one works on its own. |
