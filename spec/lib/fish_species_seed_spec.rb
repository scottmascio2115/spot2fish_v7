# frozen_string_literal: true

require 'rails_helper'

# Guards the data file that `rake catches:seed_fishes` (and db/seeds.rb) load.
RSpec.describe 'fish species seed data' do
  let(:species) { YAML.safe_load_file(Rails.root.join('db/data/fish_species.yml')) }

  def upsert!(entries)
    entries.each { |attrs| Fish.find_or_initialize_by(name: attrs['name']).update!(attrs.except('name')) }
  end

  it 'lists species with unique names' do
    names = species.map { |s| s['name'] }
    expect(names).to all(be_present)
    expect(names.uniq).to eq(names)
  end

  it 'only uses recognized water types' do
    expect(species.map { |s| s['water_type'] }.uniq).to all(be_in(Fish.water_types.keys))
  end

  it 'creates a valid Fish for every entry' do
    expect { upsert!(species) }.to change(Fish, :count).by(species.size)
    expect(Fish.all).to all(be_valid)
  end

  it 'is idempotent — re-running upserts rather than duplicating' do
    upsert!(species)
    expect { upsert!(species) }.not_to change(Fish, :count)
  end
end
