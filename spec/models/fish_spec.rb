# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Fish, type: :model do
  it 'maps to the fishes table' do
    expect(described_class.table_name).to eq('fishes')
  end

  it 'is valid with a name' do
    expect(build(:fish, name: 'Largemouth Bass')).to be_valid
  end

  it 'requires a name' do
    expect(build(:fish, name: nil)).not_to be_valid
  end

  it 'requires a unique name' do
    create(:fish, name: 'Walleye')
    expect(build(:fish, name: 'Walleye')).not_to be_valid
  end

  it 'exposes water_type as an enum' do
    expect(build(:fish, water_type: 'saltwater')).to be_saltwater
  end

  it 'blocks deletion while catches reference it' do
    fish = create(:fish)
    create(:catch, fish: fish)
    expect(fish.destroy).to be_falsey
    expect(fish.errors[:base]).to be_present
  end

  # Fish IS the species catalog the Trophy Case is keyed on (table `fishes`),
  # seeded from db/data/fish_species.yml by db/seeds.rb.
  describe 'species catalog seed' do
    let(:seed) { YAML.safe_load_file(Rails.root.join('db/data/fish_species.yml')) }

    it 'lists a healthy spread of freshwater and saltwater species' do
      expect(seed.size).to be >= 20
    end

    it 'has globally unique species names' do
      names = seed.map { |attrs| attrs['name'] }
      expect(names.uniq.size).to eq(names.size)
    end

    it 'upserts every catalog entry into the fishes table' do
      seed.each { |attrs| Fish.find_or_initialize_by(name: attrs['name']).update!(attrs.except('name')) }
      expect(Fish.count).to eq(seed.size)
    end
  end
end
