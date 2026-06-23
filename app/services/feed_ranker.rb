# frozen_string_literal: true

require 'digest/md5'

# Orders an in-memory list of feed items (Posts and Spots) by a blended score so
# the feed feels fresh while still surfacing recent, engaging content. The
# ordering is deterministic for a given `seed`, so it stays stable across the
# paginated requests of one load but rotates when the seed changes. The home
# feed passes a fresh seed per load (reshuffle on refresh); AnglerRanker seeds
# per login from current_sign_in_at.
class FeedRanker
  # Recency contribution halves every HALF_LIFE of item age.
  HALF_LIFE = 3.days.to_f

  # Relative weights of each scoring component (each component is ~0..1).
  WEIGHTS = { recency: 1.0, engagement: 0.6, jitter: 0.8 }.freeze

  # items:       Array of Post/Spot
  # seed:        Integer, stable within a session, rotates per login
  # like_counts: { [type, id] => count } prefetched to avoid N+1
  def initialize(items, seed:, like_counts: {}, now: Time.current)
    @items = items
    @seed = seed.to_i
    @like_counts = like_counts
    @now = now
  end

  def ranked
    @items.sort_by { |item| -score(item) }
  end

  private

  def score(item)
    (WEIGHTS[:recency] * recency(item)) +
      (WEIGHTS[:engagement] * engagement(item)) +
      (WEIGHTS[:jitter] * jitter(item))
  end

  # 1.0 for brand-new, decaying toward 0 with age (exponential half-life).
  def recency(item)
    age = [@now - item.created_at, 0].max
    0.5**(age / HALF_LIFE)
  end

  # Log-scaled likes squashed into 0..1 so a few viral items don't dominate.
  def engagement(item)
    likes = @like_counts.fetch([item.class.name, item.id], 0)
    1.0 - (1.0 / (1.0 + Math.log(1 + likes)))
  end

  # Deterministic per (seed, item): same seed -> same order, new seed -> reshuffle.
  def jitter(item)
    Random.new(@seed ^ item_digest(item)).rand
  end

  def item_digest(item)
    Digest::MD5.hexdigest("#{item.class.name}-#{item.id}")[0, 8].to_i(16)
  end
end
