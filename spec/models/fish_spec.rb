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
end
