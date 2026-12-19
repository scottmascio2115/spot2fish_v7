# frozen_string_literal: true

require 'rails_helper'

# Display helpers for bite reports (S2F-090), reused by the crew panel (S2F-091).
RSpec.describe SpotReportsHelper, type: :helper do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 17, 15, 0, 0) }

  around { |example| travel_to(now) { example.run } }

  def report(**attrs)
    build(:spot_report, created_at: now, **attrs)
  end

  describe '#bite_label' do
    it 'reads each bite as its label' do
      expect(%w[none slow good hot].map { |bite| helper.bite_label(report(bite:)) })
        .to eq(['Skunked (no bites)', 'Slow', 'Good', 'Hot'])
    end
  end

  describe '#bite_report_date' do
    it 'says Today, Yesterday, else the month and day' do
      expect(helper.bite_report_date(report(created_at: now.beginning_of_day))).to eq('Today')
      expect(helper.bite_report_date(report(created_at: now.end_of_day))).to eq('Today')
      expect(helper.bite_report_date(report(created_at: 1.day.ago.end_of_day))).to eq('Yesterday')
      expect(helper.bite_report_date(report(created_at: 1.day.ago.beginning_of_day))).to eq('Yesterday')
      expect(helper.bite_report_date(report(created_at: 2.days.ago.end_of_day))).to eq('Dec 15')
      expect(helper.bite_report_date(report(created_at: Time.zone.local(2026, 3, 4, 9)))).to eq('Mar 4')
    end

    it 'uses the app time zone (UTC), not the zone the time was given in' do
      # Dec 17, 01:00 at +05:00 is Dec 16, 20:00 UTC.
      expect(helper.bite_report_date(report(created_at: Time.new(2026, 12, 17, 1, 0, 0, '+05:00'))))
        .to eq('Yesterday')
    end
  end

  describe '#ice_line' do
    let(:icy) { report(ice_thickness_in: '6.5', created_at: Time.zone.local(2026, 12, 17, 8)) }

    it 'formats the ice line with the report date' do
      line = Nokogiri::HTML.fragment(helper.ice_line(icy))

      expect(line.css('p').first.text).to eq('Ice: 6.5 in (angler-reported, Dec 17)')
      expect(Nokogiri::HTML.fragment(helper.ice_line(report(ice_thickness_in: 12, created_at: 3.days.ago)))
        .css('p').first.text).to eq('Ice: 12 in (angler-reported, Dec 14)')
    end

    it 'always adds the state-agency line' do
      line = Nokogiri::HTML.fragment(helper.ice_line(icy))

      expect(line.css('p').map(&:text)).to eq(['Ice: 6.5 in (angler-reported, Dec 17)', SpotReportsHelper::ICE_DISCLAIMER])
      expect(SpotReportsHelper::ICE_DISCLAIMER)
        .to eq('Not a safety guarantee. Check ice conditions with your state agency before going out.')
    end

    it 'never says safe, verified or confirmed' do
      text = Nokogiri::HTML.fragment(helper.ice_line(icy)).text

      expect(text).not_to match(/\b(safe|verified|confirmed)\b/i)
    end

    it 'renders nothing without ice thickness' do
      expect(helper.ice_line(report(ice_thickness_in: nil))).to be_nil
    end

    it 'escapes nothing it should not: the output is plain text in paragraphs' do
      expect(helper.ice_line(icy)).to be_html_safe
      expect(Nokogiri::HTML.fragment(helper.ice_line(icy)).css('script, a')).to be_empty
    end
  end
end
