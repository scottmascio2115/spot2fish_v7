# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MoonPhase do
  it 'reports a new moon near the reference epoch' do
    phase = described_class.for(Date.new(2000, 1, 6))

    expect(phase.name).to eq('New Moon')
    expect(phase.illumination).to be <= 5
    expect(phase.rating).to eq('Excellent')
  end

  it 'reports a full moon about half a cycle later' do
    phase = described_class.for(Date.new(2000, 1, 6) + 15)

    expect(phase.name).to eq('Full Moon')
    expect(phase.illumination).to be >= 95
    expect(phase.rating).to eq('Excellent')
  end

  it 'is deterministic and needs no network' do
    date = Date.new(2026, 7, 1)

    expect(described_class.for(date).illumination).to eq(described_class.for(date).illumination)
    expect(described_class.for(date).illumination).to be_between(0, 100)
    expect(MoonPhase::PHASES).to include(described_class.for(date).name)
  end

  it 'rates mid-cycle quarter phases lower than new/full' do
    quarter = described_class.for(Date.new(2000, 1, 6) + 7) # ~first quarter

    expect(quarter.rating).to eq('Fair')
  end
end
