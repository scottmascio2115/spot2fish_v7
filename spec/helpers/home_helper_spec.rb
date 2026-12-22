# frozen_string_literal: true

require 'rails_helper'

# The landing page reads its headline counts in several places; HomeHelper
# memoises them so one render asks LandingStats (and the cache) once.
RSpec.describe HomeHelper do
  let(:counts) { LandingStats::Counts.new(anglers: 12, spots: 34, public_spots: 5) }

  before { allow(LandingStats).to receive(:fetch).and_return(counts) }

  it 'landing_stats fetches once per render' do
    3.times { expect(helper.landing_stats).to be(counts) }

    expect(LandingStats).to have_received(:fetch).once
  end

  it 'fetches again for a new render (a fresh helper instance)' do
    helper.landing_stats
    other = Object.new.extend(described_class)
    expect(other.landing_stats).to be(counts)

    expect(LandingStats).to have_received(:fetch).twice
  end
end
