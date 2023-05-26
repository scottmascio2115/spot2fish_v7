# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Spot, type: :model do
  describe 'validations' do
    it 'requires a name' do
      spot = Spot.new(name: nil)
      expect(spot).not_to be_valid
      expect(spot.errors[:name]).to include("can't be blank")
    end

    it 'requires a lat' do
      spot = Spot.new(lat: nil)
      expect(spot).not_to be_valid
      expect(spot.errors[:lat]).to include("can't be blank")
    end

    it 'requires a long' do
      spot = Spot.new(long: nil)
      expect(spot).not_to be_valid
      expect(spot.errors[:long]).to include("can't be blank")
    end
  end
end
