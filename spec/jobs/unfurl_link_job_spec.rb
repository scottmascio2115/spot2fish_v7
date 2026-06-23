# frozen_string_literal: true

require 'rails_helper'
require 'turbo/broadcastable/test_helper'

RSpec.describe UnfurlLinkJob, type: :job do
  include Turbo::Broadcastable::TestHelper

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

      it 'proceeds for a host that resolves to a public address' do
        allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
        allow_any_instance_of(described_class).to receive(:fetch_metadata).and_return(metadata)

        described_class.new.perform(post.id)

        expect(post.reload.link_title).to eq('Best Bass Spots')
      end
    end

    context 'fetching and parsing Open Graph metadata' do
      before { allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34']) }

      def http_response(body, success: true)
        instance_double(HTTParty::Response, success?: success, body: body)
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
        allow(HTTParty).to receive(:get).and_return(http_response(html))

        described_class.new.perform(post.id)

        post.reload
        expect(post.link_title).to eq('Reel Tips for Reds')
        expect(post.link_description).to eq('Where and how to land more redfish.')
        expect(post.link_image_url).to eq('https://example.com/reds.jpg')
      end

      it 'falls back to the <title> tag when og:title is absent' do
        allow(HTTParty).to receive(:get)
          .and_return(http_response('<html><head><title>Just A Title</title></head></html>'))

        described_class.new.perform(post.id)

        expect(post.reload.link_title).to eq('Just A Title')
      end

      it 'does not update the post when the response is unsuccessful' do
        allow(HTTParty).to receive(:get).and_return(http_response('nope', success: false))

        described_class.new.perform(post.id)

        expect(post.reload.link_title).to be_blank
      end
    end
  end
end
