# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FeedComposer do
  let(:default_seed) { 1234 }
  let(:anchor_epoch) { Time.current.to_i }

  # Pools of lightweight tuples; ids are disjoint per type so refs are easy to
  # trace back. Timestamps spread over the past few days.
  def pool(type, count, id_base: 0)
    Array.new(count) do |i|
      [type, id_base + i + 1, Time.zone.at(anchor_epoch - (i * 3.hours).to_i)]
    end
  end

  def compose(pools, seed: default_seed, at: anchor_epoch)
    described_class.new(pools, seed: seed, anchor: at).refs
  end

  def types_of(refs)
    refs.map(&:first)
  end

  describe 'page composition' do
    it 'fills each page with 10 videos, 5 authored items and 5 spots when pools are ample' do
      refs = compose({ videos: pool('Post', 30), authored: pool('Catch', 30, id_base: 100),
                       spots: pool('Spot', 30, id_base: 200) })

      refs.first(60).each_slice(FeedComposer::PAGE_SIZE) do |page|
        counts = types_of(page).tally
        expect(counts['Post']).to eq(10)
        expect(counts['Catch']).to eq(5)
        expect(counts['Spot']).to eq(5)
      end
    end

    it 'backfills a short pool from the others so the page still reaches 20' do
      refs = compose({ videos: pool('Post', 3), authored: pool('Catch', 40, id_base: 100),
                       spots: pool('Spot', 40, id_base: 200) })

      first_page = refs.first(FeedComposer::PAGE_SIZE)
      counts = types_of(first_page).tally
      expect(first_page.size).to eq(20)
      expect(counts['Post']).to eq(3)
      expect(counts['Catch'] + counts['Spot']).to eq(17)
    end

    it 'ends the sequence when every pool is exhausted' do
      refs = compose({ videos: pool('Post', 4), authored: pool('Catch', 3, id_base: 100),
                       spots: pool('Spot', 2, id_base: 200) })

      expect(refs.size).to eq(9)
    end

    it 'returns an empty sequence for empty pools' do
      expect(compose({})).to eq([])
    end

    it 'never repeats an item across the whole sequence' do
      refs = compose({ videos: pool('Post', 50), authored: pool('Catch', 50, id_base: 100),
                       spots: pool('Spot', 50, id_base: 200) })

      expect(refs.size).to eq(150)
      expect(refs.uniq.size).to eq(150)
    end

    it 'interleaves types within a page rather than stacking quota blocks' do
      refs = compose({ videos: pool('Post', 30), authored: pool('Catch', 30, id_base: 100),
                       spots: pool('Spot', 30, id_base: 200) })

      expect(types_of(refs.first(10)).uniq.size).to be > 1
    end
  end

  describe 'determinism (pagination invariant)' do
    it 'reproduces the identical full sequence for the same seed and anchor' do
      pools = { videos: pool('Post', 40), authored: pool('Catch', 40, id_base: 100),
                spots: pool('Spot', 40, id_base: 200) }

      expect(compose(pools)).to eq(compose(pools))
    end

    it 'produces a genuinely different first page for a new seed' do
      pools = { videos: pool('Post', 100), authored: pool('Catch', 100, id_base: 100),
                spots: pool('Spot', 100, id_base: 200) }

      first_pages = [1, 2].map { |s| compose(pools, seed: s).first(FeedComposer::PAGE_SIZE) }
      expect(first_pages[0].to_set).not_to eq(first_pages[1].to_set)
    end

    it 'favors recent items for the top of the sequence' do
      # 100 candidates spanning ~12 days; the first page should skew young.
      pools = { videos: pool('Post', 100), authored: [], spots: [] }
      ages = Array.new(200) do |s|
        compose(pools, seed: s).first(20).map { |_, id| id } # id N is (N-1)*3h old
      end.flatten

      expect(ages.sum.fdiv(ages.size)).to be < 50 # uniform sampling would average ~50.5
    end
  end
end
