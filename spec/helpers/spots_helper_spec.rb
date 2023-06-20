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
end

