# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FishHelper do
  describe '#winter_heading' do
    def note(setting) = WinterSpeciesNotes::Note.new(name: 'Walleye', setting: setting, text: 'Text.')

    it 'names the ice section for ice species and the cold-water section for the others' do
      expect(helper.winter_heading(note('ice'))).to eq('In winter and through the ice')
      expect(helper.winter_heading(note('cold_water'))).to eq('In winter and cold water')
    end

    it 'fails loudly on a setting it has no heading for' do
      expect { helper.winter_heading(note('spring')) }.to raise_error(KeyError)
    end
  end
end
