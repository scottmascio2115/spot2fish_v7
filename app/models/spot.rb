# frozen_string_literal: true

class Spot < ApplicationRecord
  include Reportable
  include Sluggable
  include LocationRefresh

  # Degrees of latitude/longitude to round to when showing a public spot to a
  # non-owner. ~0.01° ≈ 0.7 mi, enough to obscure a "honey hole" while keeping
  # the spot findable in the general area.
  APPROX_LOCATION_PRECISION = 2

  # SQL twin of display_lat/display_long for a viewer with no special access,
  # used by the `near` scope: exact for verified public spots, otherwise rounded
  # to APPROX_LOCATION_PRECISION. Written as a literal (no interpolation) so it
  # stays statically safe; the 2s are APPROX_LOCATION_PRECISION and the
  # public_spot visibility value — spec/models/spot_near_spec.rb pins both.
  NEARBY_POINT_SQL = <<~SQL.squish.freeze
    ll_to_earth(
      CASE WHEN spots.verified IS TRUE AND spots.visibility = 2
           THEN spots.lat::double precision
           ELSE round(spots.lat::numeric, 2)::double precision END,
      CASE WHEN spots.verified IS TRUE AND spots.visibility = 2
           THEN spots.long::double precision
           ELSE round(spots.long::numeric, 2)::double precision END
    )
  SQL

  has_many :user_spots, dependent: :destroy
  has_many :users, through: :user_spots
  has_many :spot_trips, dependent: :delete_all # the foreign key cascades too
  has_many :trips, through: :spot_trips
  has_many :spot_shares, dependent: :destroy
  has_many :shared_users, through: :spot_shares, source: :user
  has_many :likes, as: :likeable, dependent: :destroy
  has_many :comments, as: :commentable, dependent: :destroy
  has_many :catches, dependent: :nullify
  # Bite reports (SpotReport) go with the spot; destroy, not the FK cascade
  # alone, so their pending moderation reports go too.
  has_many :spot_reports, dependent: :destroy
  acts_as_geolocated lat: 'lat', lng: 'long'

  # Fill the human-readable location columns from the coordinates. Region-level
  # only (city/state/country) so it's safe to show even for a public "honey
  # hole" whose exact coords we deliberately round for non-owners.
  reverse_geocoded_by :lat, :long do |spot, results|
    if (geo = results.first)
      spot.city ||= geo.city
      spot.state ||= geo.state
      spot.country ||= geo.country
    end
  end

  # private_spot=0, shared=1, public_spot=2 (`private`/`public` are Ruby keywords)
  enum :visibility, { private_spot: 0, shared: 1, public_spot: 2 }

  # Full state names only ("FL" → "Florida") so public directory groupings and
  # state hubs never split between a code and its name. Legacy rows are
  # rewritten in the release by the NormalizeLegacySpotStateCodes migration
  # (`rake spots:normalize_states` does the same by hand).
  normalizes :state, with: ->(value) { UsStates.expand(value) }

  validates :name, :lat, :long, presence: true

  scope :ordered, -> { order(id: :desc) } # newest first (default)
  scope :oldest_first, -> { order(id: :asc) }
  scope :public_spots, -> { where(visibility: :public_spot) }
  # The single, hard-scoped gate for anonymous/crawlable surfaces: public spots
  # only, minus reported (under-review), smoke-test, and soft-deleted records.
  # PublicSpotsController and the sitemap derive every query from this so private
  # or shared "honey holes" can never leak.
  scope :publicly_listed, lambda {
    public_spots.not_under_review.not_smoke_owned.where(deleted_at: nil)
  }
  # Hides spots owned by automated smoke-test accounts from public surfaces.
  scope :not_smoke_owned, lambda {
    where.not(id: joins(:user_spots).where(user_spots: { user_id: User.smoke_accounts }).select('spots.id'))
  }
  scope :search_by_name, lambda { |query|
    query.present? ? where('name ILIKE ?', "%#{sanitize_sql_like(query)}%") : all
  }
  # Spots within `radius_meters` of a point, with a computed `distance` (meters)
  # column, nearest first. Built with the cube/earthdistance functions directly
  # rather than the acts_as_geolocated query helpers, whose `joins(nil)` raises
  # under Rails 8 for models without a `:through` table. lat/lng/radius are
  # coerced to floats, so they interpolate as plain numbers (no injection).
  #
  # Distance is measured to the coordinates a stranger is shown (see
  # NEARBY_POINT_SQL), never to a honey hole's exact position: the caller picks
  # the reference point, so exact distances, the radius cut-off and the ordering
  # would otherwise let anyone triangulate the real location.
  scope :near, lambda { |lat, lng, radius_meters|
    origin = "ll_to_earth(#{lat.to_f}, #{lng.to_f})"
    distance = "earth_distance(#{NEARBY_POINT_SQL}, #{origin})"
    select(Arel.sql("spots.*, #{distance} AS distance"))
      .where(Arel.sql("#{distance} <= #{radius_meters.to_f}"))
      .order(Arel.sql("#{distance} ASC"))
  }

  # Spots `user` is allowed to see: their own, ones explicitly shared with them,
  # and anything public.
  scope :visible_to, lambda { |user|
    left_joins(:user_spots, :spot_shares)
      .where('spots.visibility = :public OR user_spots.user_id = :uid OR spot_shares.user_id = :uid',
             public: visibilities[:public_spot], uid: user&.id)
      .distinct
  }

  def self.sorted(direction)
    direction == 'oldest' ? oldest_first : ordered
  end

  # Reads through the association when it's already loaded (feed/index pages
  # preload :users or :user_spots) so per-card ownership checks don't query.
  def owned_by?(user)
    return false if user.blank?
    return loaded_owner_ids.include?(user.id) if user_spots.loaded? || users.loaded?

    user_spots.exists?(user_id: user.id)
  end

  def viewable_by?(user)
    public_spot? || owned_by?(user) || shared_with?(user)
  end

  # Exact coords for the owner, a user the spot was shared with, or anyone
  # viewing a verified public spot (house-curated public access points — piers,
  # ramps — set only by import/seed tasks, never from user forms). A user's own
  # public spot stays rounded ("approximate area") for other viewers, as the
  # privacy policy promises.
  def display_lat(viewer)
    show_exact_to?(viewer) ? lat : lat.to_f.round(APPROX_LOCATION_PRECISION)
  end

  def display_long(viewer)
    show_exact_to?(viewer) ? long : long.to_f.round(APPROX_LOCATION_PRECISION)
  end

  # Best human-readable location, e.g. "Tampa, FL". Falls back to the free-text
  # location/address columns, then to nothing (callers show coords instead).
  def location_label
    city_state = [city, state].compact_blank.join(', ')
    city_state.presence || location.presence || address.presence
  end

  private

  def exact_location_for?(viewer)
    owned_by?(viewer) || shared_with?(viewer)
  end

  def show_exact_to?(viewer)
    exact_location_for?(viewer) || (public_spot? && verified?)
  end

  def shared_with?(user)
    return false if user.blank?

    if spot_shares.loaded?
      spot_shares.any? { |share| share.user_id == user.id }
    else
      spot_shares.exists?(user_id: user.id)
    end
  end

  def loaded_owner_ids
    user_spots.loaded? ? user_spots.map(&:user_id) : users.map(&:id)
  end
end
