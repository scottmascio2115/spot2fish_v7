# frozen_string_literal: true

require 'rails_helper'

# LocationRefresh decides when a spot asks Nominatim where it is. Spot is the
# only model that includes it, so it is tested through Spot. The job is only
# enqueued (the :test adapter), never performed: no network call is made.
#
# spots.lat and spots.long are NOT NULL and validated, so a spot can never be
# committed without coordinates. The concern's own "no coordinates" guard is
# reached here by clearing them in memory after the save and before the
# commit, which is when the after_commit hook reads them.
RSpec.describe LocationRefresh, type: :model do
  let(:coords) { { lat: 27.95, long: -82.46 } }
  let(:moved) { { lat: 47.6, long: -122.3 } }

  def geocoded_spot
    create(:spot, city: 'Tampa', state: 'Florida', country: 'United States', **coords)
  end

  it 'on create, geocodes only a spot with coordinates and no city' do
    spot = nil
    expect { spot = create(:spot, city: nil, **coords) }
      .to have_enqueued_job(GeocodeSpotJob).exactly(:once)
    expect(GeocodeSpotJob).to have_been_enqueued.with(spot.id, refresh: false)

    expect { create(:spot, city: '', **coords) }
      .to have_enqueued_job(GeocodeSpotJob).with(kind_of(Integer), refresh: false).exactly(:once)

    expect { create(:spot, city: 'Tampa', **coords) }.not_to have_enqueued_job(GeocodeSpotJob)

    %i[lat long].each do |missing|
      # Without a latitude or a longitude the spot is never saved at all.
      expect { expect(build(:spot, city: nil, **coords, missing => nil).save).to be(false) }
        .not_to have_enqueued_job(GeocodeSpotJob)

      # The guard itself: coordinates blank when the create commits.
      expect do
        Spot.transaction do
          spot = create(:spot, city: nil, **coords)
          spot.public_send(:"#{missing}=", nil)
        end
      end.not_to have_enqueued_job(GeocodeSpotJob)
    end
  end

  it 'on update, geocodes only a move whose location was not written in the same save' do
    spot = geocoded_spot
    expect { spot.update!(**moved) }
      .to have_enqueued_job(GeocodeSpotJob).with(spot.id, refresh: true).exactly(:once)

    # Moving only one of the two coordinates is a move too.
    expect { spot.update!(lat: 40.1) }
      .to have_enqueued_job(GeocodeSpotJob).with(spot.id, refresh: true).exactly(:once)
    expect { spot.update!(long: -100.2) }
      .to have_enqueued_job(GeocodeSpotJob).with(spot.id, refresh: true).exactly(:once)

    blank_city = create(:spot, city: 'Tampa', **coords)
    blank_city.update_columns(city: nil) # set up a spot the geocoder has not named yet, without enqueueing
    expect { blank_city.update!(**moved) }
      .to have_enqueued_job(GeocodeSpotJob).with(blank_city.id, refresh: false).exactly(:once)

    # A blank city is geocoded even when the same save writes a state.
    expect { blank_city.update!(lat: 30.3, state: 'Georgia') }
      .to have_enqueued_job(GeocodeSpotJob).with(blank_city.id, refresh: false).exactly(:once)

    { city: 'Seattle', state: 'Washington', country: 'Canada' }.each_with_index do |(column, value), index|
      located = geocoded_spot
      expect { located.update!(lat: 40.0 + index, long: -100.0 - index, column => value) }
        .not_to have_enqueued_job(GeocodeSpotJob)
    end

    unrelated = geocoded_spot
    expect { unrelated.update!(name: 'Renamed', text: 'New notes', city: 'Clearwater') }
      .not_to have_enqueued_job(GeocodeSpotJob)
    expect { unrelated.update!(**coords) }.not_to have_enqueued_job(GeocodeSpotJob)

    # Clearing the coordinates is refused by the validation, so nothing is saved.
    cleared = geocoded_spot
    expect { expect(cleared.update(lat: nil, long: nil)).to be(false) }
      .not_to have_enqueued_job(GeocodeSpotJob)

    # The guard itself: a move whose coordinates are blank when it commits.
    %i[lat long].each do |missing|
      emptied = geocoded_spot
      expect do
        Spot.transaction do
          emptied.update!(**moved)
          emptied.public_send(:"#{missing}=", nil)
        end
      end.not_to have_enqueued_job(GeocodeSpotJob)
    end
  end

  it 'does not enqueue when the save is rolled back' do
    expect do
      Spot.transaction do
        create(:spot, city: nil, **coords)
        raise ActiveRecord::Rollback
      end
    end.not_to have_enqueued_job(GeocodeSpotJob)

    spot = geocoded_spot
    expect do
      Spot.transaction do
        spot.update!(**moved)
        raise ActiveRecord::Rollback
      end
    end.not_to have_enqueued_job(GeocodeSpotJob)

    expect do
      expect do
        Spot.transaction do
          create(:spot, city: nil, **coords)
          raise ArgumentError, 'boom'
        end
      end.to raise_error(ArgumentError, 'boom')
    end.not_to have_enqueued_job(GeocodeSpotJob)
    expect(spot.reload.lat).to eq(coords[:lat])
  end

  # QA (S2F-127): a spot the geocoder has not named yet is only looked up when
  # it is created or moved. Rewriting the rule as `city.blank? || moved?` would
  # call Nominatim on every save of such a spot.
  it 'does not geocode an unnamed spot on a save that does not move it' do
    unnamed = create(:spot, city: 'Tampa', **coords)
    unnamed.update_columns(city: nil, state: nil, country: nil)
    unnamed.reload

    expect { unnamed.update!(name: 'Renamed') }.not_to have_enqueued_job(GeocodeSpotJob)
    expect { unnamed.update!(state: 'Florida') }.not_to have_enqueued_job(GeocodeSpotJob)
    expect { unnamed.save! }.not_to have_enqueued_job(GeocodeSpotJob)
    expect { unnamed.touch }.not_to have_enqueued_job(GeocodeSpotJob)
    expect { unnamed.update!(lat: coords[:lat].to_s, long: coords[:long].to_s) }
      .not_to have_enqueued_job(GeocodeSpotJob)

    expect { unnamed.update!(lat: 28.1) }
      .to have_enqueued_job(GeocodeSpotJob).with(unnamed.id, refresh: false).exactly(:once)
  end
end
