# frozen_string_literal: true

require_relative 'cop_helper'

RSpec.describe RuboCop::Cop::Spot2fish::RawSpotCoordinates, :config do
  it 'flags a raw latitude or longitude read' do
    expect_offense(<<~RUBY)
      spot.lat
           ^^^ `lat` is the exact location. Use `display_lat(viewer)` / `display_long(viewer)`, which round it for non-owners.
      @spot&.long
             ^^^^ `long` is the exact location. Use `display_lat(viewer)` / `display_long(viewer)`, which round it for non-owners.
      { lat: place.latitude, lng: place.longitude }
                                        ^^^^^^^^^ `longitude` is the exact location. Use `display_lat(viewer)` / `display_long(viewer)`, which round it for non-owners.
                   ^^^^^^^^ `latitude` is the exact location. Use `display_lat(viewer)` / `display_long(viewer)`, which round it for non-owners.
    RUBY
  end

  it 'accepts the fuzzing readers, hash keys and unrelated calls' do
    expect_no_offenses(<<~RUBY)
      spot.display_lat(current_user)
      spot.display_long(current_user)
      params[:lat]
      f.md_text_field :lat, label: 'Latitude'
      Date.current.to_fs(:long)
      long
    RUBY
  end
end
