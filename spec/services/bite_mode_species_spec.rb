# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BiteModeSpecies do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:spot) { create(:spot, users: [user]) }
  let(:other_spot) { create(:spot, users: [user]) }

  # The test database may already hold the seeded catalog, so the fallback
  # species are looked up by name rather than created blindly.
  def species(name) = Fish.find_or_create_by!(name: name)

  def log(fish, at:, times: 1)
    create_list(:catch, times, user: user, fish: fish, spot: at)
  end

  before { freeze_time }

  it 'orders by count at the spot, then overall, then the fallback list' do
    pike = species('Spotfish Pike')
    perch = species('Spotfish Perch')
    gar = species('Elsewhere Gar')
    log(perch, at: spot, times: 1)
    log(pike, at: spot, times: 2)
    log(gar, at: other_spot, times: 5)
    # Another angler's catches at the same spot never count.
    create_list(:catch, 9, fish: species('Strangers Carp'), spot: spot)

    expect(described_class.for(user, spot).map(&:name)).to eq(['Spotfish Pike', 'Spotfish Perch', 'Elsewhere Gar'])
  end

  it 'fills the rest from the fallback list in its order, skipping species already chosen' do
    BiteModeSpecies::FALLBACK.each { |name| species(name) }
    log(species('Largemouth Bass'), at: spot)
    log(species('Walleye'), at: other_spot)

    expect(described_class.for(user, spot).map(&:name)).to eq(['Largemouth Bass', 'Walleye', 'Bluegill'])
  end

  it 'breaks ties by name' do
    log(species('Zander Tie'), at: spot)
    log(species('Asp Tie'), at: spot)
    log(species('Muskie Tie'), at: other_spot)
    log(species('Burbot Tie'), at: other_spot)

    expect(described_class.for(user, spot).map(&:name)).to eq(['Asp Tie', 'Zander Tie', 'Burbot Tie'])
  end

  it 'breaks a tie at the spot by the count anywhere, then by name' do
    log(species('Alder Tie'), at: spot)
    log(species('Yarrow Tie'), at: spot)
    log(species('Yarrow Tie'), at: other_spot, times: 3)
    log(species('Birch Tie'), at: spot)

    expect(described_class.for(user, spot).map(&:name)).to eq(['Yarrow Tie', 'Alder Tie', 'Birch Tie'])
  end

  it 'a new angler gets the first three fallback species' do
    BiteModeSpecies::FALLBACK.each { |name| species(name) }

    expect(described_class.for(user, spot).map(&:name)).to eq(['Largemouth Bass', 'Bluegill', 'Black Crappie'])
  end

  it 'honours a different limit' do
    BiteModeSpecies::FALLBACK.each { |name| species(name) }

    expect(described_class.for(user, spot, limit: 5).map(&:name)).to eq(BiteModeSpecies::FALLBACK)
  end

  it 'returns fewer when the catalog lacks the fallback species' do
    Fish.where(name: BiteModeSpecies::FALLBACK).find_each { |fish| fish.update!(name: "Renamed #{fish.id}") }
    log(species('Lonely Shad'), at: spot)

    expect(described_class.for(user, spot).map(&:name)).to eq(['Lonely Shad'])
  end

  it 'runs at most three queries' do
    log(species('Query Bream'), at: spot)
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { described_class.for(user, spot) }

    expect(queries.size).to be <= 3
  end
end
