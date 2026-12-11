# frozen_string_literal: true

require 'rails_helper'

# The policy ships report-only: browsers log violations but block nothing.
# These guard against it being switched to enforcing by accident.
RSpec.describe 'Content Security Policy', type: :request do
  let(:report_only) { response.headers['Content-Security-Policy-Report-Only'] }
  let(:enforcing) { response.headers['Content-Security-Policy'] }

  shared_examples 'a report-only policy' do
    it 'sends the report-only header and no enforcing header' do
      expect(response).to have_http_status(:ok)
      expect(report_only).to be_present
      expect(enforcing).to be_nil
    end
  end

  context 'on a public web page' do
    before { get faq_path }

    it_behaves_like 'a report-only policy'

    it 'covers the origins the layouts load' do
      expect(report_only).to include("default-src 'self'", "object-src 'none'")
      expect(report_only).to match(%r{script-src [^;]*https://challenges\.cloudflare\.com})
      expect(report_only).to match(%r{style-src [^;]*https://fonts\.googleapis\.com})
      expect(report_only).to match(%r{font-src [^;]*https://fonts\.gstatic\.com})
      expect(report_only).to match(%r{frame-src [^;]*https://www\.youtube-nocookie\.com})
    end

    it 'does not send reports anywhere' do
      expect(report_only).not_to include('report-uri', 'report-to')
    end
  end

  context 'in the Hotwire Native app variant' do
    before { get faq_path, headers: { 'User-Agent' => 'Spot2fish Turbo Native iOS' } }

    it_behaves_like 'a report-only policy'
  end
end
