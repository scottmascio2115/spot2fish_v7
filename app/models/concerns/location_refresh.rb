# frozen_string_literal: true

# Keeps a geocoded record's city/state/country in step with its coordinates by
# enqueueing GeocodeSpotJob after the saves that need it. Requires an including
# model with `lat`, `long`, `city`, `state` and `country` columns.
module LocationRefresh
  extend ActiveSupport::Concern

  included do
    after_commit :enqueue_geocode, on: %i[create update], if: :should_geocode?
  end

  private

  # Geocode when a new spot has coordinates but no city yet, or when an existing
  # spot's coordinates changed (its stored city/state/country then describe the
  # old place). Unrelated saves never geocode, which keeps us off Nominatim.
  def should_geocode?
    return false unless lat.present? && long.present?
    return city.blank? if previously_new_record?

    moved? && (city.blank? || !location_set_in_this_save?)
  end

  def moved?
    saved_change_to_lat? || saved_change_to_long?
  end

  # A save that moves the spot AND writes its location (seeders, imports) has
  # already said where it is; don't overwrite that with a lookup.
  def location_set_in_this_save?
    saved_change_to_city? || saved_change_to_state? || saved_change_to_country?
  end

  def enqueue_geocode
    GeocodeSpotJob.perform_later(id, refresh: city.present?)
  end
end
