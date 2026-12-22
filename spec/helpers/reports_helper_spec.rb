# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ReportsHelper, type: :helper do
  describe '#reported_content_preview for a bite report' do
    it 'shows the bite label, the note and the ice thickness' do
      report = build(:spot_report, bite: :hot, note: 'Perch on the drop-off', ice_thickness_in: '6.5')

      expect(helper.reported_content_preview(report)).to eq('Hot — Perch on the drop-off — Ice 6.5 in')
    end

    it 'reads "none" as a real result and drops what was left blank' do
      expect(helper.reported_content_preview(build(:spot_report, bite: :none))).to eq('Skunked (no bites)')
      expect(helper.reported_content_preview(build(:spot_report, bite: :good, ice_thickness_in: 12)))
        .to eq('Good — Ice 12 in')
    end
  end
end
