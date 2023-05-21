# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ApplicationHelper, type: :helper do
  describe '#bootstrap_alert_class' do
    it 'returns the correct class for notice' do
      expect(bootstrap_alert_class('notice')).to eq('success')
    end

    it 'returns the correct class for alert' do
      expect(bootstrap_alert_class('alert')).to eq('danger')
    end

    it 'returns the correct class for warning' do
      expect(bootstrap_alert_class('warning')).to eq('warning')
    end

    it 'returns the default class for unknown types' do
      expect(bootstrap_alert_class('unknown')).to eq('info')
    end
  end
end
