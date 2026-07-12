# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'spots:rename_generic_imports rake task' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:task) { Rake::Task['spots:rename_generic_imports'] }
  let(:generic_name) { 'A Great Public Spot2fish' }

  before { task.reenable }

  it 'renames geocoded spots to their city and regenerates the generic slug' do
    spot = create(:spot, :public, name: generic_name, city: 'Toronto', state: 'Ontario')
    expect(spot.slug).to start_with('a-great-public-spot2fish')

    task.invoke

    expect(spot.reload).to have_attributes(name: 'Toronto', slug: 'toronto-ontario')
  end

  it 'falls back to country and renames private spots without touching their slug' do
    no_state = create(:spot, :public, name: generic_name, city: nil, state: nil, country: 'Panama')
    hidden = create(:spot, name: generic_name, city: 'Austin', state: 'Texas')

    task.invoke

    expect(no_state.reload.name).to eq('Panama')
    expect(hidden.reload).to have_attributes(name: 'Austin', slug: nil)
  end

  it 'skips ungecoded spots and leaves other names alone' do
    ungeocoded = create(:spot, name: generic_name, city: nil, state: nil, country: nil)
    named = create(:spot, :public, name: 'Santa Monica Pier', city: 'Santa Monica', state: 'California')

    task.invoke

    expect(ungeocoded.reload.name).to eq(generic_name)
    expect(named.reload.name).to eq('Santa Monica Pier')
  end

  it 'is idempotent across repeated runs' do
    spot = create(:spot, :public, name: generic_name, city: 'Toronto', state: 'Ontario')
    task.invoke
    task.reenable

    expect { task.invoke }.not_to(change { spot.reload.attributes })
  end
end
