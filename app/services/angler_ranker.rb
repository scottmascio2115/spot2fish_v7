# frozen_string_literal: true

require 'digest/md5'

# Orders an in-memory list of anglers (Users) by a blended score so each surface
# that shows "people to follow" feels purposeful and distinct. Like FeedRanker,
# the ordering is deterministic for a given `seed` (stable across paginated
# requests in a session, rotating per login) and pure — all DB work happens up
# front in `stats_for` so scoring never triggers a query.
#
# Two weight profiles drive the two surfaces:
#   :directory — the Anglers index: a "who's who" browse, popularity/richness-led.
#   :discovery — Discover's suggestions: tailored "fresh faces", relevance-led with
#                heavy rotation.
class AnglerRanker
  # Activity contribution halves every HALF_LIFE of inactivity (last sign-in age).
  HALF_LIFE = 14.days.to_f

  # Fields that make up a "complete" profile (each present field adds 1/COUNT).
  COMPLETENESS_FIELDS = %i[bio experience_level favorite_species home_water].freeze

  WEIGHTS = {
    directory: { popularity: 1.0, content: 0.7, completeness: 0.6,
                 relevance: 0.5, activity: 0.4, jitter: 0.3 },
    discovery: { popularity: 0.3, content: 0.4, completeness: 0.4,
                 relevance: 1.0, activity: 0.8, jitter: 1.0 }
  }.freeze

  # Batched aggregate signals for a set of candidate users, computed in a handful
  # of grouped queries (mirrors FeedController#grouped_likes) to avoid N+1s.
  def self.stats_for(user_ids, viewer:)
    ids = Array(user_ids)
    return empty_stats if ids.empty?

    {
      followers: counts(Follow.where(followed_id: ids), :followed_id),
      spots: public_spot_counts(ids),
      posts: counts(Post.where(user_id: ids), :user_id),
      mutuals: counts(Follow.where(follower_id: viewer.following.ids, followed_id: ids), :followed_id)
    }
  end

  def self.counts(relation, column)
    relation.group(column).count
  end

  def self.public_spot_counts(ids)
    Spot.public_spots.joins(:user_spots)
        .where(user_spots: { user_id: ids })
        .group('user_spots.user_id').count
  end

  def self.empty_stats
    { followers: {}, spots: {}, posts: {}, mutuals: {} }
  end

  # Convenience: prefetch stats and return the ranked users in one call.
  def self.rank(users, viewer:, seed:, profile: :directory)
    new(users, viewer: viewer, seed: seed, profile: profile,
               stats: stats_for(users.map(&:id), viewer: viewer)).ranked
  end

  # users:   Array of User (preload avatars via .with_attached_avatar)
  # viewer:  the current_user, used for relevance signals
  # seed:    Integer, stable within a session, rotates per login
  # profile: :directory or :discovery
  # stats:   bundle from .stats_for (injectable for tests)
  def initialize(users, viewer:, seed:, profile: :directory, stats: nil)
    @users = users
    @viewer = viewer
    @seed = seed.to_i
    @weights = WEIGHTS.fetch(profile)
    @stats = stats || self.class.empty_stats
    @viewer_styles = Array(viewer&.fishing_styles)
    @now = Time.current
  end

  def ranked
    @users.sort_by { |user| -score(user) }
  end

  private

  def score(user)
    @weights.sum { |component, weight| weight * send(component, user) }
  end

  def popularity(user)
    squash(@stats[:followers].fetch(user.id, 0))
  end

  def content(user)
    squash(@stats[:spots].fetch(user.id, 0) + @stats[:posts].fetch(user.id, 0))
  end

  def completeness(user)
    present = COMPLETENESS_FIELDS.count { |field| user.public_send(field).present? }
    present += 1 if user.avatar.attached?
    present.to_f / (COMPLETENESS_FIELDS.size + 1)
  end

  # Average of fishing-style overlap (Jaccard) and friends-of-friends mutuals.
  def relevance(user)
    (style_overlap(user) + squash(@stats[:mutuals].fetch(user.id, 0))) / 2.0
  end

  def activity(user)
    return 0.0 if user.last_sign_in_at.blank?

    age = [@now - user.last_sign_in_at, 0].max
    0.5**(age / HALF_LIFE)
  end

  # Deterministic per (seed, user): same seed -> same order, new seed -> reshuffle.
  def jitter(user)
    Random.new(@seed ^ user_digest(user)).rand
  end

  def style_overlap(user)
    styles = Array(user.fishing_styles)
    return 0.0 if @viewer_styles.empty? || styles.empty?

    intersection = (@viewer_styles & styles).size
    union = (@viewer_styles | styles).size
    union.zero? ? 0.0 : intersection.to_f / union
  end

  # Log-scaled count squashed into 0..1 so a few popular anglers don't dominate.
  def squash(count)
    1.0 - (1.0 / (1.0 + Math.log(1 + count)))
  end

  def user_digest(user)
    Digest::MD5.hexdigest("User-#{user.id}")[0, 8].to_i(16)
  end
end
