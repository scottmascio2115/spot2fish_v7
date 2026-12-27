# frozen_string_literal: true

require 'rails_helper'

# The policy is enforced: browsers block what it does not allow. These guard
# the header itself; spec/support/csp_violations.rb makes every JS system
# example fail when the browser blocks something the pages need.
RSpec.describe 'Content Security Policy', type: :request do
  let(:report_only) { response.headers['Content-Security-Policy-Report-Only'] }
  let(:enforcing) { response.headers['Content-Security-Policy'] }

  shared_examples 'an enforced policy' do
    it 'sends the enforcing header and no report-only header' do
      expect(response).to have_http_status(:ok)
      expect(enforcing).to be_present
      expect(report_only).to be_nil
    end
  end

  context 'on a public web page' do
    before { get faq_path }

    it_behaves_like 'an enforced policy'

    it 'covers the origins the layouts load' do
      expect(enforcing).to include("default-src 'self'")
      expect(enforcing).to match(%r{script-src [^;]*https://challenges\.cloudflare\.com})
      expect(enforcing).to match(%r{style-src [^;]*https://fonts\.googleapis\.com})
      expect(enforcing).to match(%r{font-src [^;]*https://fonts\.gstatic\.com})
      expect(enforcing).to match(%r{frame-src [^;]*https://www\.youtube-nocookie\.com})
    end

    it 'allows frames only from the hosts the pages embed' do
      frame_sources = enforcing[/frame-src ([^;]*)/, 1].split

      expect(frame_sources).to contain_exactly(
        "'self'", 'https://www.youtube-nocookie.com', 'https://player.vimeo.com',
        'https://*.google.com', 'https://challenges.cloudflare.com'
      )
    end

    it 'refuses plugins, a foreign <base>, forms posting elsewhere and framing by other sites' do
      expect(enforcing).to include("object-src 'none'", "base-uri 'self'", "form-action 'self'",
                                   "frame-ancestors 'self'")
    end

    it 'allows scripts from no scheme wholesale' do
      script_sources = enforcing[/script-src ([^;]*)/, 1].split

      expect(script_sources).not_to include('*', 'https:', 'http:', 'data:', "'unsafe-eval'")
    end

    it 'does not send reports anywhere' do
      expect(enforcing).not_to include('report-uri', 'report-to')
    end
  end

  context 'in the Hotwire Native app variant' do
    before { get faq_path, headers: { 'User-Agent' => 'Spot2fish Turbo Native iOS' } }

    it_behaves_like 'an enforced policy'
  end

  context 'when signed in' do
    before do
      sign_in create(:user)
      get feed_path
    end

    it_behaves_like 'an enforced policy'
  end

  # The switch back is read once, at boot, so it is checked on the setting.
  describe 'the CSP_REPORT_ONLY switch' do
    it 'is off unless the variable is set' do
      expect(ENV.fetch('CSP_REPORT_ONLY', nil)).to be_blank
      expect(Rails.application.config.content_security_policy_report_only).to be(false)
    end
  end

  describe 'the other browser-facing headers' do
    before { get faq_path }

    it 'limits browser features to location on this origin' do
      policy = response.headers['Permissions-Policy']

      expect(policy).to include('geolocation=(self)', 'camera=()', 'microphone=()', 'payment=()')
    end

    it 'keeps framing, sniffing and referrer protections' do
      expect(response.headers).to include('X-Frame-Options' => 'SAMEORIGIN', 'X-Content-Type-Options' => 'nosniff',
                                          'Referrer-Policy' => 'strict-origin-when-cross-origin')
    end
  end
end
