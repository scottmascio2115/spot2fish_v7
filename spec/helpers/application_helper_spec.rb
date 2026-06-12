# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ApplicationHelper, type: :helper do
  describe '#flash_css_class' do
    it 'returns the correct class for notice' do
      expect(flash_css_class('notice')).to eq('success')
    end

    it 'returns the correct class for alert' do
      expect(flash_css_class('alert')).to eq('error')
    end

    it 'returns the correct class for warning' do
      expect(flash_css_class('warning')).to eq('warning')
    end

    it 'returns the default class for unknown types' do
      expect(flash_css_class('unknown')).to eq('info')
    end
  end
end
