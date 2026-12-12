# frozen_string_literal: true

# Two-letter US postal codes → full state names. Spot#state stores full names
# (Nominatim geocoding returns them), but imports/seeds have historically used
# codes, splitting directory groupings ("AL" vs "Alabama"). Spot normalizes its
# state through .expand; the NormalizeLegacySpotStateCodes migration rewrites
# old rows in the release (`rake spots:normalize_states` does it by hand).
module UsStates
  NAMES_BY_CODE = {
    'AL' => 'Alabama', 'AK' => 'Alaska', 'AZ' => 'Arizona', 'AR' => 'Arkansas',
    'CA' => 'California', 'CO' => 'Colorado', 'CT' => 'Connecticut',
    'DE' => 'Delaware', 'DC' => 'District of Columbia', 'FL' => 'Florida',
    'GA' => 'Georgia', 'HI' => 'Hawaii', 'ID' => 'Idaho', 'IL' => 'Illinois',
    'IN' => 'Indiana', 'IA' => 'Iowa', 'KS' => 'Kansas', 'KY' => 'Kentucky',
    'LA' => 'Louisiana', 'ME' => 'Maine', 'MD' => 'Maryland',
    'MA' => 'Massachusetts', 'MI' => 'Michigan', 'MN' => 'Minnesota',
    'MS' => 'Mississippi', 'MO' => 'Missouri', 'MT' => 'Montana',
    'NE' => 'Nebraska', 'NV' => 'Nevada', 'NH' => 'New Hampshire',
    'NJ' => 'New Jersey', 'NM' => 'New Mexico', 'NY' => 'New York',
    'NC' => 'North Carolina', 'ND' => 'North Dakota', 'OH' => 'Ohio',
    'OK' => 'Oklahoma', 'OR' => 'Oregon', 'PA' => 'Pennsylvania',
    'RI' => 'Rhode Island', 'SC' => 'South Carolina', 'SD' => 'South Dakota',
    'TN' => 'Tennessee', 'TX' => 'Texas', 'UT' => 'Utah', 'VT' => 'Vermont',
    'VA' => 'Virginia', 'WA' => 'Washington', 'WV' => 'West Virginia',
    'WI' => 'Wisconsin', 'WY' => 'Wyoming'
  }.freeze

  # Expands a two-letter US code ("FL", "fl") to its full name. Anything else —
  # full names, non-US regions (Canadian province codes don't collide with US
  # ones), nil — passes through untouched.
  def self.expand(value)
    NAMES_BY_CODE.fetch(value.to_s.strip.upcase, value)
  end
end
