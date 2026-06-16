# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FeedRanker do
  let(:now) { Time.current }

  # Lightweight stand-in so we don't hit the DB for pure scoring tests.
  def item(klass, id, created_at)
    instance_double(klass.name, class: klass, id: id, created_at: created_at)
  end

  def ids_in_order(items, **opts)
    described_class.new(items, now: now, **opts).ranked.map(&:id)
  end

  it 'returns an empty array for empty input' do
    expect(described_class.new([], seed: 1, now: now).ranked).to eq([])
  end

  it 'is deterministic for the same seed (pagination safety)' do
    items = Array.new(15) { |i| item(Post, i, now - i.hours) }

    first  = ids_in_order(items, seed: 42)
    second = ids_in_order(items, seed: 42)

    expect(first).to eq(second)
  end

  it 'reshuffles when the seed changes' do
    # Same timestamp for every item so only the jitter component decides order.
    items = Array.new(20) { |i| item(Post, i, now) }

    expect(ids_in_order(items, seed: 1)).not_to eq(ids_in_order(items, seed: 2))
  end

  it 'ranks a newer item above a much older one when likes and seed are equal' do
    fresh = item(Post, 1, now)
    stale = item(Post, 2, now - 30.days)

    # Jitter is bounded (<= 0.8); a 30-day age gap dominates regardless of seed.
    100.times do |seed|
      expect(ids_in_order([stale, fresh], seed: seed).first).to eq(1)
    end
  end

  it 'ranks a more-liked item above an equally-aged one with fewer likes' do
    popular = item(Post, 1, now - 2.days)
    quiet   = item(Post, 2, now - 2.days)
    like_counts = { ['Post', 1] => 50, ['Post', 2] => 0 }

    # Run across seeds: engagement should win the large majority of the time.
    popular_first = (0...50).count do |seed|
      ids_in_order([popular, quiet], seed: seed, like_counts: like_counts).first == 1
    end

    expect(popular_first).to be > 40
  end

  it 'treats missing like counts as zero engagement' do
    items = [item(Post, 1, now), item(Spot, 2, now)]

    expect { ids_in_order(items, seed: 1) }.not_to raise_error
  end
end
