# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UsStates do
  it 'expands every US code case-insensitively and passes anything else through' do
    expect(UsStates::NAMES_BY_CODE.size).to eq(51)
    expect(UsStates::NAMES_BY_CODE.values.uniq.size).to eq(51)
    expect(UsStates::NAMES_BY_CODE.keys).to all(match(/\A[A-Z]{2}\z/))

    # Pinned pairs, so an edit to the table itself is caught.
    { 'FL' => 'Florida', 'DC' => 'District of Columbia', 'WY' => 'Wyoming' }.each do |code, name|
      expect(UsStates::NAMES_BY_CODE.fetch(code)).to eq(name)
    end

    UsStates::NAMES_BY_CODE.each do |code, name|
      expect(UsStates.expand(code)).to eq(name)
      expect(UsStates.expand(code.downcase)).to eq(name)
      expect(UsStates.expand(" #{code} ")).to eq(name)
      expect(UsStates.expand("#{code.downcase}\t")).to eq(name)
    end
    expect(UsStates.expand('fl')).to eq('Florida')
    expect(UsStates.expand(' FL ')).to eq('Florida')
    expect(UsStates.expand('Fl')).to eq('Florida')

    ['Florida', 'District of Columbia', 'ON', 'BC', 'QC', 'Ontario', 'XX', 'FLA', 'F', ''].each do |value|
      expect(UsStates.expand(value)).to equal(value)
    end
    expect(UsStates.expand(nil)).to be_nil
  end
end
