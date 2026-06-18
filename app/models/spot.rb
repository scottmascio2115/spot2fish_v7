# frozen_string_literal: true

class Spot < ApplicationRecord
  include Reportable

  # Degrees of latitude/longitude to round to when showing a public spot to a
  # non-owner. ~0.01° ≈ 0.7 mi, enough to obscure a "honey hole" while keeping
  # the spot findable in the general area.
  APPROX_LOCATION_PRECISION = 2

  has_many :user_spots, dependent: :destroy
  has_many :users, through: :user_spots
  has_many :spot_trips
  has_many :trips, through: :spot_trips
  has_many :spot_shares, dependent: :destroy
  has_many :shared_users, through: :spot_shares, source: :user
  has_many :likes, as: :likeable, dependent: :destroy
  has_many :catches, dependent: :destroy
  acts_as_geolocated lat: 'lat', lng: 'long'

  # private_spot=0, shared=1, public_spot=2 (`private`/`public` are Ruby keywords)
  enum :visibility, { private_spot: 0, shared: 1, public_spot: 2 }

  validates :name, presence: true
  validates :lat, presence: true
  validates :long, presence: true

  scope :ordered, -> { order(id: :desc) } # newest first (default)
  scope :oldest_first, -> { order(id: :asc) }
  scope :public_spots, -> { where(visibility: :public_spot) }
  scope :search_by_name, lambda { |query|
    query.present? ? where('name ILIKE ?', "%#{sanitize_sql_like(query)}%") : all
  }
  # Spots within `radius_meters` of a point, with a computed `distance` (meters)
  # column, nearest first. Built with the cube/earthdistance functions directly
  # rather than the acts_as_geolocated query helpers, whose `joins(nil)` raises
  # under Rails 8 for models without a `:through` table. lat/lng/radius are
  # coerced to floats, so they interpolate as plain numbers (no injection).
  scope :near, lambda { |lat, lng, radius_meters|
    origin = "ll_to_earth(#{lat.to_f}, #{lng.to_f})"
    spot_point = 'll_to_earth(spots.lat::double precision, spots.long::double precision)'
    distance = "earth_distance(#{spot_point}, #{origin})"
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

  def owned_by?(user)
    user.present? && user_spots.exists?(user_id: user.id)
  end

  def viewable_by?(user)
    public_spot? || owned_by?(user) || (user.present? && spot_shares.exists?(user_id: user.id))
  end

  # Exact coords for the owner or a user the spot was shared with; rounded
  # ("approximate area") for everyone else viewing a public spot.
  def display_lat(viewer)
    exact_location_for?(viewer) ? lat : lat.to_f.round(APPROX_LOCATION_PRECISION)
  end

  def display_long(viewer)
    exact_location_for?(viewer) ? long : long.to_f.round(APPROX_LOCATION_PRECISION)
  end

  private

  def exact_location_for?(viewer)
    owned_by?(viewer) || (viewer.present? && spot_shares.exists?(user_id: viewer.id))
  end
end
