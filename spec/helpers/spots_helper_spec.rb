# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SpotsHelper, type: :helper do
  describe '#capitalize_name' do
    it 'capitalizes the name' do
      name = 'john doe'
      capitalized_name = helper.capitalize_name(name)
      expect(capitalized_name).to eq('John Doe')
    end

    it 'returns nil if the name is nil' do
      name = nil
      capitalized_name = helper.capitalize_name(name)
      expect(capitalized_name).to be_nil
    end

    it 'returns an empty string if the name is an empty string' do
      name = ''
      capitalized_name = helper.capitalize_name(name)
      expect(capitalized_name).to eq(nil)
    end
  end

  describe '#visibility_badge' do
    before { helper.extend(MaterialHelper) }

    it 'renders the matching label for each visibility' do
      expect(helper.visibility_badge(build(:spot))).to include('Private')
      expect(helper.visibility_badge(build(:spot, :shared))).to include('Shared')
      expect(helper.visibility_badge(build(:spot, :public))).to include('Public')
    end

    it 'returns html-safe markup' do
      expect(helper.visibility_badge(build(:spot, :public))).to be_html_safe
    end
  end

  describe '#spot_distance_label' do
    it 'returns nil when the spot has no distance attribute' do
      expect(helper.spot_distance_label(build(:spot))).to be_nil
    end

    it 'returns nil when distance is blank' do
      expect(helper.spot_distance_label(double(distance: nil))).to be_nil
    end

    it 'converts meters to miles' do
      expect(helper.spot_distance_label(double(distance: 3218.68))).to eq('2.0 mi away')
    end
  end
end
