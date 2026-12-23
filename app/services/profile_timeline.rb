# frozen_string_literal: true

# Builds an angler's public profile timeline — their posts, public spots, public
# catches, and trophies — newest first, narrowed to a content-type filter.
# Trophies are grouped with catches (a trophy is a milestone on a catch),
# mirroring the home feed's filter. An unknown filter falls back to "all".
class ProfileTimeline
  TYPES = %w[all posts spots catches].freeze

  # Which source methods feed each filter. Recasts ride along with posts (a
  # recast is a reposted post); trophies with catches (a trophy tops a catch).
  SOURCES = { 'posts' => %i[posts recasts], 'spots' => %i[spots],
              'catches' => %i[catches trophies] }.freeze

  # Normalizes a raw :type param to an allow-listed filter value.
  def self.normalize_type(param)
    TYPES.include?(param) ? param : 'all'
  end

  attr_reader :type

  def initialize(user, type:)
    @user = user
    @type = self.class.normalize_type(type)
  end

  def items
    SOURCES.select { |kind, _| show?(kind) }
           .values.flatten
           .flat_map { |source| send(source) }
           .sort_by(&:created_at).reverse
  end

  private

  # Whether the given content type belongs in the current filter view.
  def show?(kind)
    ['all', kind].include?(type)
  end

  def posts
    @user.posts.not_under_review
         .includes(:likes, :recasts, user: { avatar_attachment: :blob }).with_attached_photo.to_a
  end

  # Posts this angler reposted, surfaced on their timeline keyed on the recast's
  # own created_at (see feed/_item, which renders the "recast this" lead-in).
  # Recasts of their own posts are skipped to avoid a near-duplicate card.
  # Eager-loading mirrors FeedSources#recast_includes to keep prosopite quiet.
  def recasts
    @user.recasts.visible.where.not(posts: { user_id: @user.id })
         .includes(user: { avatar_attachment: :blob },
                   post: [:likes, :recasts, { user: { avatar_attachment: :blob }, photo_attachment: :blob }]).to_a
  end

  def spots
    @user.spots.public_spots.not_under_review
         .includes(:likes, :spot_shares, users: { avatar_attachment: :blob }).to_a
  end

  def catches
    @user.catches.shared_publicly.not_under_review
         .includes(:likes, :fish, :spot, user: { avatar_attachment: :blob }).with_attached_photo.to_a
  end

  def trophies
    Trophy.visible.joins(:catch).where(catches: { user_id: @user.id })
          .includes(:fish, :likes,
                    catch: { spot: :reports, photo_attachment: :blob, user: { avatar_attachment: :blob } }).to_a
  end
end
