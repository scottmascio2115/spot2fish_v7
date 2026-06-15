# frozen_string_literal: true

module SpotsHelper
  METERS_PER_MILE = 1609.34

  VISIBILITY_BADGES = {
    'private_spot' => { icon: 'lock', label: 'Private' },
    'shared' => { icon: 'group', label: 'Shared' },
    'public_spot' => { icon: 'public', label: 'Public' }
  }.freeze

  def capitalize_name(name)
    name.titleize if name.present?
  end

  # Small chip describing who can see a spot.
  def visibility_badge(spot)
    badge = VISIBILITY_BADGES[spot.visibility]
    return if badge.nil?

    content_tag(:span, class: 'm3-chip m3-chip--static') do
      safe_join([m3_icon(badge[:icon]), badge[:label]], ' ')
    end
  end

  # Distance label for Discover cards. `selecting_distance_from` adds a
  # `distance` attribute (meters) to each spot when a reference point is given.
  def spot_distance_label(spot)
    return unless spot.respond_to?(:distance) && spot.distance.present?

    "#{(spot.distance.to_f / METERS_PER_MILE).round(1)} mi away"
  end
end
