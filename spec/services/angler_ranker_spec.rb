# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AnglerRanker do
  # Viewer with a couple of fishing styles so the relevance signal has something
  # to match against. Stats are injected, so candidates can be lightweight stubs.
  let(:viewer) { build_stubbed(:user, fishing_styles: %w[Fly Bass]) }

  def angler(id, **attrs)
    build_stubbed(:user, id: id, **attrs)
  end

  def empty_stats
    described_class.empty_stats
  end

  # How often `winner` lands on top of `list` across a fixed band of seeds — lets
  # us assert on biased-but-jittered outcomes deterministically.
  def top_count(list, winner, profile:, stats:, seeds: 0...100)
    seeds.count do |seed|
      described_class.new(list, viewer: viewer, seed: seed, profile: profile, stats: stats)
                     .ranked.first == winner
    end
  end

  describe ':directory profile' do
    it 'ranks a more-followed angler above an empty one regardless of jitter' do
      popular = angler(1)
      ghost   = angler(2)
      stats = empty_stats.merge(followers: { 1 => 50 })

      # Popularity (weight 1.0, ~0.8) dwarfs the directory jitter swing (weight 0.3),
      # so the popular angler wins for every seed.
      100.times do |seed|
        ranked = described_class.new([ghost, popular], viewer: viewer, seed: seed,
                                                       profile: :directory, stats: stats).ranked
        expect(ranked.first).to eq(popular)
      end
    end
  end

  describe ':discovery profile' do
    it 'boosts an angler who shares the viewer’s fishing styles' do
      matched   = angler(1, fishing_styles: %w[Fly Bass])
      unmatched = angler(2, fishing_styles: %w[Ice])

      wins = top_count([unmatched, matched], matched, profile: :discovery, stats: empty_stats)
      expect(wins).to be > 70 # styles-only edge; ~87% expected, comfortably biased
    end
  end

  it 'leans on popularity more under :directory than under :discovery' do
    popular  = angler(1, fishing_styles: [], last_sign_in_at: 60.days.ago)
    tailored = angler(2, fishing_styles: %w[Fly Bass], last_sign_in_at: Time.current)
    stats = empty_stats.merge(followers: { 1 => 100 })
    list = [popular, tailored]

    directory_wins = top_count(list, popular, profile: :directory, stats: stats)
    discovery_wins = top_count(list, popular, profile: :discovery, stats: stats)

    expect(directory_wins).to be > discovery_wins
  end

  it 'is deterministic for a fixed seed' do
    list = [angler(1), angler(2, fishing_styles: %w[Fly]), angler(3)]
    args = { viewer: viewer, seed: 42, profile: :discovery, stats: empty_stats }

    expect(described_class.new(list, **args).ranked).to eq(described_class.new(list, **args).ranked)
  end

  describe '.stats_for' do
    it 'returns empty buckets for no ids without querying' do
      expect(described_class.stats_for([], viewer: viewer)).to eq(described_class.empty_stats)
    end

    it 'batches follower, spot, post, and mutual counts' do
      viewer  = create(:user)
      star    = create(:user)
      mutual  = create(:user)

      viewer.follow(mutual)   # viewer -> mutual
      mutual.follow(star)     # mutual -> star  (so `star` is a friend-of-friend)
      create(:user).follow(star) # a plain follower of star
      create(:spot, :public, users: [star])
      create(:post, user: star)

      stats = described_class.stats_for([star.id], viewer: viewer)

      expect(stats[:followers][star.id]).to eq(2)
      expect(stats[:spots][star.id]).to eq(1)
      expect(stats[:posts][star.id]).to eq(1)
      expect(stats[:mutuals][star.id]).to eq(1)
    end
  end
end
