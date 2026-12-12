# frozen_string_literal: true

require 'rails_helper'

# Fonts are self-hosted and no layout may make a page wait for another
# company's server: a render-blocking third-party stylesheet or script also
# blocks the deferred bundle, so when that host stalls Turbo never starts and
# the iOS shell's web view never leaves its spinner.
#
# e2e/gates/third_party.spec.ts proves the behaviour in a browser with every
# third-party host unreachable; this pins the markup, including the tags the
# browser suite cannot reach (Turnstile, analytics: not configured in CI).
RSpec.describe 'Font and third-party loading strategy', type: :request do
  let(:document) { Nokogiri::HTML(response.body) }
  let(:native_agent) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

  def third_party?(url)
    url.to_s.match?(%r{\A(https?:)?//})
  end

  shared_examples 'a layout that waits for no third party' do
    it 'links no third-party stylesheet' do
      expect(response).to have_http_status(:ok)
      sheets = document.css('link[rel~="stylesheet"]').pluck('href')
      expect(sheets).not_to be_empty
      expect(sheets.select { |href| third_party?(href) }).to eq([])
    end

    it 'loads every third-party script async or deferred' do
      blocking = document.css('script[src]').select do |script|
        third_party?(script['src']) && !script.key?('async') && !script.key?('defer')
      end
      expect(blocking.pluck('src')).to eq([])
    end

    it 'has no hint for the font hosts it no longer uses' do
      hints = document.css('link[rel="preconnect"], link[rel="dns-prefetch"], link[rel="preload"]').pluck('href')
      expect(hints.grep(/fonts\.(googleapis|gstatic)\.com/)).to eq([])
      expect(response.body).not_to include('fonts.googleapis.com', 'fonts.gstatic.com')
    end

    it 'preloads the self-hosted icon font from fingerprinted assets' do
      preload = document.at_css('link[rel="preload"][as="font"]')
      expect(preload['href']).to match(%r{\A/assets/material-symbols-outlined-\h{64}\.woff2\z})
      expect(preload['type']).to eq('font/woff2')
      # Without crossorigin a font preload is fetched twice.
      expect(preload['crossorigin']).to eq('anonymous')
    end
  end

  describe 'landing layout' do
    before { get root_path }

    it_behaves_like 'a layout that waits for no third party'
  end

  describe 'public layout' do
    before { get faq_path }

    it_behaves_like 'a layout that waits for no third party'
  end

  describe 'application layout (a map page, with Turnstile configured)' do
    before do
      allow(TurnstileVerifier).to receive(:configured?).and_return(true)
      sign_in create(:user)
      get spots_path
    end

    it_behaves_like 'a layout that waits for no third party'

    it 'still loads the map and Turnstile scripts (async)' do
      sources = document.css('script[src][async]').pluck('src')
      expect(sources).to include(a_string_starting_with('https://maps.googleapis.com/'),
                                 a_string_starting_with('https://challenges.cloudflare.com/'))
    end
  end

  describe 'app variant layout' do
    before do
      sign_in create(:user)
      get feed_path, headers: { 'User-Agent' => native_agent }
    end

    it_behaves_like 'a layout that waits for no third party'
  end

  describe 'app variant of the public layout' do
    before { get faq_path, headers: { 'User-Agent' => native_agent } }

    it_behaves_like 'a layout that waits for no third party'
  end

  describe 'admin layout' do
    before do
      sign_in create(:user, :admin)
      get admin_root_path
    end

    it_behaves_like 'a layout that waits for no third party'
  end

  describe 'analytics tags (production only)' do
    before { allow(Rails.env).to receive(:production?).and_return(true) }

    it 'loads Google Analytics async' do
      allow_any_instance_of(SeoHelper).to receive(:ga_measurement_id).and_return('G-TEST')
      get faq_path
      tag = document.at_css('script[src*="googletagmanager.com"]')
      expect(tag.key?('async')).to be(true)
    end

    it 'loads Plausible deferred' do
      allow_any_instance_of(SeoHelper).to receive_messages(ga_measurement_id: nil, plausible_domain: 'example.test')
      get faq_path
      tag = document.at_css('script[src*="plausible.io"]')
      expect(tag.key?('defer')).to be(true)
    end
  end

  describe 'the stylesheet' do
    let(:css) { Rails.application.assets['application.css'].to_s }
    let(:faces) { css.scan(/@font-face\s*\{[^}]*\}/) }

    it 'declares only self-hosted, fingerprinted WOFF2 files' do
      urls = faces.flat_map { |face| face.scan(/url\(([^)]+)\)/).flatten }
      expect(urls).not_to be_empty
      expect(urls).to all(match(%r{\A/assets/(roboto-[a-z-]+|material-symbols-outlined)-\h{64}\.woff2\z}))
      expect(css).not_to match(/fonts\.(googleapis|gstatic)\.com/)
    end

    it 'swaps text in and never shows icon names as text' do
      roboto, icons = faces.partition { |face| face.include?('Roboto') }
      expect(roboto.size).to eq(27) # nine scripts at 400, 500 and 700
      expect(roboto).to all(match(/font-display:\s*swap/))
      # `swap` on the icon font would spell every icon out ("dynamic_feed")
      # until the file arrived; `block` keeps the glyph box empty instead.
      expect(icons.size).to eq(1)
      expect(icons.first).to match(/font-display:\s*block/)
    end
  end
end
