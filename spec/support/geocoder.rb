# frozen_string_literal: true

require 'geocoder'

# Use Geocoder's offline test lookup so reverse_geocode never hits Nominatim.
# A default stub gives every coordinate a deterministic city/state/country;
# individual specs can override with Geocoder::Lookup::Test.add_stub.
Geocoder.configure(lookup: :test)

Geocoder::Lookup::Test.set_default_stub(
  [
    {
      'coordinates' => [0, 0],
      'city' => 'Testville',
      'state' => 'Test State',
      'country' => 'Testland'
    }
  ]
)
