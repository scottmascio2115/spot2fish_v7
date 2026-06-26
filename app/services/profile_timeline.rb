# frozen_string_literal: true

# Builds an angler's public profile timeline — their posts, public spots, public
# catches, and trophies — newest first, narrowed to a content-type filter.
# Trophies are grouped with catches (a trophy is a milestone on a catch),
# mirroring the home feed's filter. An unknown filter falls back to "all".
class ProfileTimeline
  TYPES = %w[all posts spots catches].freeze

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
    items = []
    items.concat(posts)    if show?('posts')
    items.concat(spots)    if show?('spots')
    items.concat(catches)  if show?('catches')
    items.concat(trophies) if show?('catches')
    items.sort_by(&:created_at).reverse
  end

  private

  # Whether the given content type belongs in the current filter view.
  def show?(kind)
    type == 'all' || type == kind
  end

  def posts
    @user.posts.not_under_review
         .includes(:likes, user: { avatar_attachment: :blob }).with_attached_photo.to_a
  end

  def spots
    @user.spots.public_spots.not_under_review
         .includes(:likes, users: { avatar_attachment: :blob }).to_a
  end

  def catches
    @user.catches.shared_publicly.not_under_review
         .includes(:likes, :fish, :spot, user: { avatar_attachment: :blob }).with_attached_photo.to_a
  end

  def trophies
    Trophy.not_under_review.joins(:catch).where(catches: { user_id: @user.id })
          .includes(:fish, comments: :user,
                           catch: [:spot, { photo_attachment: :blob, user: { avatar_attachment: :blob } }]).to_a
  end
end
