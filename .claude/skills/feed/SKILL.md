---
name: feed
description: Feed composition & determinism invariants (FeedComposer, FeedSources, FeedRanker, seed/anchor pagination). Use when touching the home feed, discover, ranking, or infinite scroll.
---

# Feed — determinism is the contract

The "All" feed is a per-page recipe assembled by `FeedComposer` from `FeedSources` candidate pools; filtered views (`?type=`) rank with `FeedRanker`. The whole design guarantees: **a fresh load reshuffles, but one load's pages never dupe or drop items.**

## The invariants (breaking any = subtle pagination bugs)

- The composed sequence is a **pure function of (seed, anchor, pools)**. Page N is a slice of that sequence.
- `FeedController` mints a random `feed_seed` per fresh load and threads it through pagination as `:seed`, together with the pool anchor `:at` (epoch seconds). **Never ignore `:seed`/`:at` on paged requests**; `next_page_url` must keep carrying both (plus `:type`).
- `:at` is named `:at` because **`:anchor` is Rails' reserved URL-fragment option** — don't rename it back.
- Recency weights inside `FeedComposer` must use the **anchor, never wall-clock time** — re-deriving weights from `Time.current` on later pages drifts the sort keys and breaks the no-dupe/no-drop guarantee.
- `FeedSources#anchor_time` freezes pool membership for the load (bounded to the newest `WINDOW` = 300 candidates per pool, anchor bumped +1s so content created within the anchor second is included).

## The recipe

`FeedComposer::QUOTAS` — per page of 20: **10 videos** (public video posts platform-wide, `Post.videos` via `link_provider`), **5 authored** (posts/catches/trophies from your crew), **5 spots**; short pools backfill in QUOTAS order, then the page shuffles with `Random.new(seed ^ page_no)`. Pool ordering is Efraimidis–Spirakis weighted sampling (recency weight, `HALF_LIFE` 3 days, `MIN_WEIGHT` floor so old items still rotate in).

## Related seeds — don't conflate

- `feed_seed`: random per fresh feed load, lives in the URL.
- `RankingSeed` (from `current_sign_in_at`): per-login, backs `AnglerRanker` for discover/profile suggestions — stable within a session, not per-load.

## When changing feed code

- Hydration goes through `FeedSources` so cards keep their eager loading — prosopite raises on N+1 in test (`CommentPreload` for comment counts, `AnglerStats` for angler cards).
- The determinism properties are spec'd — `spec/services/feed_composer_spec.rb` ("determinism (pagination invariant)": same seed+anchor ⇒ identical sequence, new seed ⇒ different first page, no repeats across the sequence) and `spec/requests/feed_spec.rb` (stable order for a given seed, seed + anchor carried in pagination links, "never duplicates or drops an item across the pages of one load"). If a change legitimately alters composition, update those specs deliberately — never delete the property assertions to get green.
