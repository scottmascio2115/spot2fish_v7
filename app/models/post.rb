# frozen_string_literal: true

# A user-authored feed post: free-form fishing content with an optional photo
# and/or an optional link (a fishing video or blog). Video links to allowlisted
# providers render as embeds; other links render as link cards.
class Post < ApplicationRecord
  include Reportable
  include PhotoModeratable

  # Link providers whose posts render as inline video embeds. Posts with one of
  # these count as "videos" in the feed's composed mix.
  VIDEO_PROVIDERS = %w[youtube vimeo].freeze

  belongs_to :user
  has_one_attached :photo
  moderates_photo :photo
  accepts_image :photo
  has_many :likes, as: :likeable, dependent: :destroy
  has_many :comments, as: :commentable, dependent: :destroy
  has_many :recasts, dependent: :destroy

  validate :body_photo_or_link_present
  validate :link_url_is_http, if: -> { link_url.present? }

  before_save :assign_link_provider, if: :link_url_changed?

  scope :ordered, -> { order(created_at: :desc) }
  scope :videos, -> { where(link_provider: VIDEO_PROVIDERS) }
  # NULL-safe complement of :videos — plain text posts have a NULL provider,
  # which a bare `where.not` would silently drop.
  scope :non_videos, -> { where(link_provider: nil).or(where.not(link_provider: VIDEO_PROVIDERS)) }

  def link?
    link_url.present?
  end

  # A web page the app may fetch and keep a preview of. Not a shared catch: the
  # post would still tell of it after the catch turned private (S2F-167).
  def previewable_link?
    link_provider == 'web' && !CatchShare.link?(link_url)
  end

  def embeddable_link
    @embeddable_link ||= EmbeddableLink.new(link_url)
  end

  # Safe embed URL for allowlisted video providers, or nil.
  def video_embed_url
    return unless link?

    embeddable_link.embed_url
  end

  private

  def body_photo_or_link_present
    return if body.present? || photo.attached? || link_url.present?

    errors.add(:base, 'Post must have text, a photo, or a link')
  end

  def link_url_is_http
    return if EmbeddableLink.new(link_url).valid?

    errors.add(:link_url, 'must be a valid http(s) URL')
  end

  def assign_link_provider
    self.link_provider = link_url.present? ? EmbeddableLink.new(link_url).provider : nil
  end
end
