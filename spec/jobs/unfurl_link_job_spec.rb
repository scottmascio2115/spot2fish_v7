# frozen_string_literal: true

require 'rails_helper'
require 'turbo/broadcastable/test_helper'
require 'webmock/rspec/matchers'

RSpec.describe UnfurlLinkJob, type: :job do
  include Turbo::Broadcastable::TestHelper
  include WebMock::API
  include WebMock::Matchers

  let(:post) { create(:post, body: nil, link_url: 'https://example.com/article', link_provider: 'web') }
  let(:metadata) do
    { link_title: 'Best Bass Spots', link_description: 'A guide', link_image_url: 'https://example.com/og.jpg' }
  end

  describe '#perform' do
    context 'when metadata is found' do
      before do
        allow_any_instance_of(described_class).to receive(:unfurlable?).and_return(true)
        allow_any_instance_of(described_class).to receive(:fetch_metadata).and_return(metadata)
      end

      it 'stores the unfurled metadata on the post' do
        described_class.new.perform(post.id)
        expect(post.reload.link_title).to eq('Best Bass Spots')
      end

      it 'broadcasts the populated link card to the post stream' do
        expect(Turbo::StreamsChannel).to receive(:broadcast_update_to)
          .with(post, hash_including(target: ActionView::RecordIdentifier.dom_id(post, :link)))
        described_class.new.perform(post.id)
      end

      # Guards the background-job render context: the broadcast renders posts/_link
      # with no request and no current_user, so a regression that reaches for either
      # would be swallowed by the job's rescue and only surface in production.
      it 'broadcasts a fully rendered link card targeting the post link region' do
        described_class.new.perform(post.id)

        streams = capture_turbo_stream_broadcasts(post)
        expect(streams.size).to eq(1)
        action = streams.first
        expect(action['target']).to eq(ActionView::RecordIdentifier.dom_id(post, :link))
        expect(action.to_html).to include('m3-post-card__link-card').and include('Best Bass Spots')
      end
    end

    context 'when no metadata is found' do
      before do
        allow_any_instance_of(described_class).to receive(:unfurlable?).and_return(true)
        allow_any_instance_of(described_class).to receive(:fetch_metadata).and_return({})
      end

      it 'does not broadcast' do
        expect(Turbo::StreamsChannel).not_to receive(:broadcast_update_to)
        described_class.new.perform(post.id)
      end
    end

    # SSRF guard: the job must refuse to fetch hosts that resolve to private,
    # loopback, or unresolvable addresses before any HTTP request is made.
    context 'with the SSRF guard' do
      it 'refuses a host that resolves to a private address' do
        allow(Resolv).to receive(:getaddresses).and_return(['10.0.0.5'])
        expect_any_instance_of(described_class).not_to receive(:fetch_metadata)

        described_class.new.perform(post.id)
      end

      it 'refuses a loopback host' do
        allow(Resolv).to receive(:getaddresses).and_return(['127.0.0.1'])
        expect_any_instance_of(described_class).not_to receive(:fetch_metadata)

        described_class.new.perform(post.id)
      end

      it 'refuses a host that does not resolve' do
        allow(Resolv).to receive(:getaddresses).and_raise(Resolv::ResolvError)
        expect_any_instance_of(described_class).not_to receive(:fetch_metadata)

        described_class.new.perform(post.id)
      end

      # Deprecated IPv6 forms that wrap an IPv4 address (S2F-180): nothing is
      # stubbed but DNS and the site, so a request would show up in WebMock.
      it 'skips a link whose host resolves to ::127.0.0.1 or ::ffff:0:7f00:1 without fetching it' do
        WebMock.enable!
        WebMock.disable_net_connect!
        page = stub_request(:any, /.*/)
               .to_return(status: 200, body: '<meta property="og:title" content="Internal admin">')

        %w[::127.0.0.1 ::ffff:0:7f00:1].each do |address|
          allow(Resolv).to receive(:getaddresses).and_return([address])

          described_class.new.perform(post.id)

          expect(post.reload).to have_attributes(link_title: be_blank, link_description: be_blank,
                                                 link_image_url: be_blank)
        end
        expect(page).not_to have_been_requested
      ensure
        WebMock.allow_net_connect!
        WebMock.reset!
        WebMock.disable!
      end

      it 'proceeds for a host that resolves to a public address' do
        allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
        allow_any_instance_of(described_class).to receive(:fetch_metadata).and_return(metadata)

        described_class.new.perform(post.id)

        expect(post.reload.link_title).to eq('Best Bass Spots')
      end
    end

    # S2F-167: a post keeps no copy of a shared catch, which may turn private.
    context 'with a shared-catch link' do
      let(:share_url) { "https://spot2fish.com/c/#{CatchShare.token_for(create(:catch, :public))}" }
      let(:html) { '<html><head><meta property="og:title" content="24 in walleye"></head></html>' }
      let(:preview) { post.reload.attributes.values_at('link_title', 'link_description', 'link_image_url') }

      before { allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34']) }

      it 'never fetches a shared-catch link' do
        post.update!(link_url: share_url)
        expect(PublicPageFetcher).not_to receive(:fetch)

        described_class.new.perform(post.id)

        expect(preview).to all(be_nil)
      end

      it 'stores nothing when a link redirects to a shared catch' do
        allow(PublicPageFetcher).to receive(:fetch).with(post.link_url)
                                                   .and_return(PublicPageFetcher::Page.new(share_url, html))
        expect(Turbo::StreamsChannel).not_to receive(:broadcast_update_to)

        described_class.new.perform(post.id)

        expect(PublicPageFetcher).to have_received(:fetch).once
        expect(preview).to all(be_nil)
      end

      # Through the real fetcher: the check needs the address it ended at, after
      # every hop, not the one that was pasted or the one the redirect spelled.
      context 'when real redirects are followed' do
        include WebMock::API
        include WebMock::Matchers

        around do |example|
          WebMock.enable!
          WebMock.disable_net_connect!
          example.run
        ensure
          WebMock.allow_net_connect!
          WebMock.reset!
          WebMock.disable!
        end

        it 'stores nothing when a chain of redirects ends at a shared catch' do
          share_path = URI(share_url).path
          stub_request(:get, post.link_url).to_return(status: 301, headers: { 'Location' => 'http://spot2fish.com/x' })
          stub_request(:get, 'http://spot2fish.com/x')
            .to_return(status: 302, headers: { 'Location' => "/x/..#{share_path}?utm_source=short" })
          page = stub_request(:get, "http://spot2fish.com#{share_path}?utm_source=short").to_return(body: html)

          described_class.new.perform(post.id)

          expect(page).to have_been_requested.once
          expect(preview).to all(be_nil)
        end
      end

      it "still unfurls another site's /c/ page" do
        url = 'https://video.example.com/c/some-channel'
        post.update!(link_url: url)
        allow(PublicPageFetcher).to receive(:fetch).with(url).and_return(PublicPageFetcher::Page.new(url, html))

        described_class.new.perform(post.id)

        expect(post.reload.link_title).to eq('24 in walleye')
      end
    end

    context 'fetching and parsing Open Graph metadata' do
      before { allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34']) }

      def page(body)
        PublicPageFetcher::Page.new('https://example.com/article', body)
      end

      it 'extracts og: tags and stores them on the post' do
        html = <<~HTML
          <html><head>
            <title>Fallback Title</title>
            <meta property="og:title" content="Reel Tips for Reds">
            <meta property="og:description" content="Where and how to land more redfish.">
            <meta property="og:image" content="https://example.com/reds.jpg">
          </head></html>
        HTML
        allow(PublicPageFetcher).to receive(:fetch).and_return(page(html))

        described_class.new.perform(post.id)

        post.reload
        expect(post.link_title).to eq('Reel Tips for Reds')
        expect(post.link_description).to eq('Where and how to land more redfish.')
        expect(post.link_image_url).to eq('https://example.com/reds.jpg')
      end

      it 'falls back to the <title> tag when og:title is absent' do
        allow(PublicPageFetcher).to receive(:fetch)
          .and_return(page('<html><head><title>Just A Title</title></head></html>'))

        described_class.new.perform(post.id)

        expect(post.reload.link_title).to eq('Just A Title')
      end

      it 'does not update the post when the response is unsuccessful' do
        allow(PublicPageFetcher).to receive(:fetch).and_return(nil)

        described_class.new.perform(post.id)

        expect(post.reload.link_title).to be_blank
      end
    end
  end
end
