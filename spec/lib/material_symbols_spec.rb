# frozen_string_literal: true

require 'rails_helper'

# The served icon font is a subset. An icon missing from it renders as its
# name in plain text, so every icon the source can render must be listed (and
# the font rebuilt from the list: `bin/rails fonts:material_symbols`).
RSpec.describe MaterialSymbols do
  it 'finds the icons the views, helpers, controllers, styles and scripts use' do
    expect(described_class.used).to include(
      'menu',              # <md-icon> in the app bar
      'dynamic_feed',      # <span class="material-symbols-outlined">
      'favorite',          # m3_icon helper
      'person_pin_circle', # icon: option
      'play_circle',       # feed filter segment table
      'article',           # profile filter segment table (%w[])
      'chevron_right',     # SCSS content
      'light_mode'         # set from theme_controller.js
    )
  end

  it 'has every icon in use in the committed subset' do
    missing = described_class.used - described_class.listed
    expect(missing).to be_empty, <<~MESSAGE
      Icons used but not in the self-hosted font: #{missing.join(', ')}.
      Run `bin/rails fonts:material_symbols` and commit the font and the list.
    MESSAGE
  end

  it 'ships no icon that nothing uses' do
    expect(described_class.listed - described_class.used).to eq([])
  end

  it 'keeps the subset small (the whole font is about 4 MB)' do
    expect(described_class::FONT.size).to be < 60_000
  end
end
