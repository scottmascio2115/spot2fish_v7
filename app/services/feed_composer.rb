# frozen_string_literal: true

require 'digest/md5'

# Composes the "All" feed as fixed-recipe pages: each page of 20 aims for
# 10 videos, 5 authored items (posts/catches/trophies) and 5 spots, drawn from
# candidate pools of lightweight [type, id, created_at] tuples.
#
# Within each pool, items are ordered by Efraimidis–Spirakis weighted sampling:
# sort key r**(1/w) where r is a deterministic per-(seed, item) random draw and
# w a recency weight. An item's chance of reaching the top is proportional to
# its recency, so a fresh seed genuinely rotates what each page shows, while
# the same seed reproduces the identical full sequence — page N is a pure slice
# of a function of (seed, anchor, pools), so pagination never dupes or drops.
#
# `anchor` (epoch seconds) is the "now" for recency weights. It must be the
# same anchor that froze pool membership in the queries: re-deriving weights
# from wall-clock time on later pages would drift the sort keys and break the
# pagination invariant.
class FeedComposer
  # Recency weight halves every HALF_LIFE of item age.
  HALF_LIFE = 3.days.to_f

  # Weight floor so old items still rotate in occasionally instead of being
  # permanently buried.
  MIN_WEIGHT = 0.02

  PAGE_SIZE = 20

  # Per-page recipe. Also the deterministic backfill order when a pool runs
  # short of its quota.
  QUOTAS = { videos: 10, authored: 5, spots: 5 }.freeze

  # pools:  { videos:, authored:, spots: } => Array of [type, id, created_at]
  # seed:   Integer, stable within one load, rotates per fresh load
  # anchor: Integer epoch seconds; froze pool membership, doubles as "now"
  def initialize(pools, seed:, anchor:)
    @pools = pools
    @seed = seed.to_i
    @anchor = anchor.to_f
  end

  # The full composed sequence of [type, id] refs, assembled page by page.
  def refs
    queues = QUOTAS.keys.index_with { |pool| pool_order(@pools.fetch(pool, [])) }
    sequence = []
    page_no = 0
    sequence.concat(assemble_page(queues, page_no += 1)) until queues.each_value.all?(&:empty?)
    sequence.map { |type, id, _created_at| [type, id] }
  end

  private

  # One page: each pool's quota from its not-yet-consumed remainder, backfilled
  # to PAGE_SIZE in QUOTAS order when a pool runs dry, then shuffled so types
  # interleave instead of stacking in quota blocks.
  def assemble_page(queues, page_no)
    page = QUOTAS.flat_map { |pool, quota| queues[pool].shift(quota) }
    QUOTAS.each_key do |pool|
      break if page.size >= PAGE_SIZE

      page.concat(queues[pool].shift(PAGE_SIZE - page.size))
    end
    page.shuffle(random: Random.new(@seed ^ page_no))
  end

  def pool_order(entries)
    entries.sort_by do |type, id, created_at|
      r = Random.new(@seed ^ item_digest(type, id)).rand
      -(r**(1.0 / weight(created_at)))
    end
  end

  def weight(created_at)
    age = [@anchor - created_at.to_f, 0].max
    [0.5**(age / HALF_LIFE), MIN_WEIGHT].max
  end

  # Same trick as FeedRanker#item_digest: a stable per-item value to fold into
  # the seed so each item gets its own deterministic draw.
  def item_digest(type, id)
    Digest::MD5.hexdigest("#{type}-#{id}")[0, 8].to_i(16)
  end
end
