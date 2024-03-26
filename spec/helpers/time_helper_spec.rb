# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TimeHelper, type: :helper do
  describe '#format_time_to_et' do
    it 'formats the time to Eastern Time (ET)' do
      time_string = '2024-03-22 12:00:00 UTC'.to_time
      formatted_time = helper.format_time_to_et(time_string)

      expect(formatted_time).to eq('March 22, 2024 08:00 AM EDT')
    end

    it 'handles nil input gracefully' do
      formatted_time = helper.format_time_to_et(nil)

      expect(formatted_time).to be_nil
    end
  end
end
