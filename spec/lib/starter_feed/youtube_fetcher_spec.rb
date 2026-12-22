# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StarterFeed::YoutubeFetcher do
  subject(:fetcher) { described_class.new(api_key: 'test-key') }

  let(:search_payload) do
    {
      'items' => [
        {
          'id' => { 'videoId' => 'abc123' },
          'snippet' => {
            'title' => 'Snook on the Flats', 'channelTitle' => 'Inshore TV',
            'thumbnails' => { 'high' => { 'url' => 'https://i.ytimg.com/vi/abc123/hqdefault.jpg' } }
          }
        }
      ]
    }
  end
  let(:channel_payload) { { 'items' => [{ 'id' => 'UCresolved' }] } }

  before do
    allow(HTTParty).to receive(:get) do |url, _opts|
      payload = url == described_class::CHANNELS_URL ? channel_payload : search_payload
      instance_double(HTTParty::Response, success?: true, code: 200, parsed_response: payload)
    end
  end

  it 'requires an API key' do
    expect { described_class.new(api_key: nil) }.to raise_error(ArgumentError)
  end

  # Runtime env (S2F-125): the default api_key is ENV.fetch('YOUTUBE_API_KEY', nil).
  it 'reads YOUTUBE_API_KEY by default and refuses to start without it' do
    allow(ENV).to receive(:fetch).and_call_original

    allow(ENV).to receive(:fetch).with('YOUTUBE_API_KEY', nil).and_return('test-youtube-key')
    default_fetcher = described_class.new
    expect(HTTParty).not_to have_received(:get) # construction makes no call
    default_fetcher.run
    expect(HTTParty).to have_received(:get).with(
      described_class::SEARCH_URL, hash_including(query: hash_including(key: 'test-youtube-key'))
    ).at_least(:once)

    [nil, ''].each do |value|
      allow(ENV).to receive(:fetch).with('YOUTUBE_API_KEY', nil).and_return(value)
      expect { described_class.new }.to raise_error(ArgumentError, /YOUTUBE_API_KEY/)
    end
  end

  describe 'keyword fallback (no personalities)' do
    it 'maps API results to canonical watch URLs shaped for videos.yml' do
      video = fetcher.run.first

      expect(video['url']).to eq('https://www.youtube.com/watch?v=abc123')
      expect(video['title']).to eq('Snook on the Flats')
      expect(video['channel']).to eq('Inshore TV')
      expect(video['link_image_url']).to eq('https://i.ytimg.com/vi/abc123/hqdefault.jpg')
    end

    it 'requests only embeddable, safe-search videos via keyword query' do
      fetcher.run

      expect(HTTParty).to have_received(:get).with(
        described_class::SEARCH_URL,
        hash_including(query: hash_including(q: be_present, type: 'video',
                                             videoEmbeddable: 'true', safeSearch: 'strict'))
      ).at_least(:once)
    end

    it 'de-duplicates videos returned across persona queries' do
      expect(fetcher.run.pluck('url')).to eq(['https://www.youtube.com/watch?v=abc123'])
    end
  end

  describe 'sourcing from trusted personalities' do
    subject(:fetcher) { described_class.new(api_key: 'test-key', personalities: ['@Trusted']) }

    it 'resolves the handle, then pulls videos from that channel' do
      fetcher.run

      expect(HTTParty).to have_received(:get).with(
        described_class::CHANNELS_URL, hash_including(query: hash_including(forHandle: '@Trusted'))
      )
      expect(HTTParty).to have_received(:get).with(
        described_class::SEARCH_URL, hash_including(query: hash_including(channelId: 'UCresolved'))
      ).at_least(:once)
    end

    it 'pulls a mix of recent and popular videos' do
      fetcher.run

      described_class::ORDERS.each do |order|
        expect(HTTParty).to have_received(:get).with(
          described_class::SEARCH_URL, hash_including(query: hash_including(order: order))
        )
      end
    end

    it 'accepts hash entries with a handle key' do
      described_class.new(api_key: 'test-key', personalities: [{ 'handle' => '@Trusted' }]).run

      expect(HTTParty).to have_received(:get).with(
        described_class::CHANNELS_URL, hash_including(query: hash_including(forHandle: '@Trusted'))
      )
    end

    it 'de-duplicates videos across orders and channels' do
      expect(fetcher.run.pluck('url')).to eq(['https://www.youtube.com/watch?v=abc123'])
    end

    it 'uses a channel_id directly, without resolving it via the channels endpoint' do
      described_class.new(api_key: 'test-key',
                          personalities: [{ 'channel_id' => 'UCdirect0000000000000000' }]).run

      expect(HTTParty).not_to have_received(:get).with(described_class::CHANNELS_URL, anything)
      expect(HTTParty).to have_received(:get).with(
        described_class::SEARCH_URL, hash_including(query: hash_including(channelId: 'UCdirect0000000000000000'))
      ).at_least(:once)
    end

    context 'when a handle cannot be resolved' do
      let(:channel_payload) { { 'items' => [] } }

      it 'skips it without hitting search or raising' do
        expect(fetcher.run).to eq([])
        expect(HTTParty).not_to have_received(:get).with(described_class::SEARCH_URL, anything)
      end
    end
  end

  describe '#recent_uploads' do
    subject(:fetcher) do
      described_class.new(api_key: 'test-key', per_channel: 2,
                          personalities: [{ 'channel_id' => 'UCdirect0000000000000000' }])
    end

    let(:playlist_payload) do
      {
        'items' => [
          { 'snippet' => {
            'resourceId' => { 'videoId' => 'up1' },
            'title' => 'Topwater Bass Blowups', 'channelTitle' => 'Trusted',
            'thumbnails' => { 'high' => { 'url' => 'https://i.ytimg.com/vi/up1/hqdefault.jpg' } }
          } },
          { 'snippet' => {
            'resourceId' => { 'videoId' => 'off1' },
            'title' => 'My New Car Tour', 'description' => 'vlog day'
          } }
        ]
      }
    end

    before do
      allow(HTTParty).to receive(:get) do |url, _opts|
        payload = url == described_class::CHANNELS_URL ? channel_payload : playlist_payload
        instance_double(HTTParty::Response, success?: true, code: 200, parsed_response: payload)
      end
    end

    it 'pulls from the channel uploads playlist (UC→UU) instead of quota-heavy search' do
      fetcher.recent_uploads

      expect(HTTParty).to have_received(:get).with(
        described_class::PLAYLIST_ITEMS_URL,
        hash_including(query: hash_including(playlistId: 'UUdirect0000000000000000', maxResults: 2))
      )
      expect(HTTParty).not_to have_received(:get).with(described_class::SEARCH_URL, anything)
    end

    it 'maps playlist items to the videos.yml shape, dropping off-topic uploads' do
      videos = fetcher.recent_uploads

      expect(videos.pluck('url')).to eq(['https://www.youtube.com/watch?v=up1'])
      expect(videos.first['title']).to eq('Topwater Bass Blowups')
      expect(videos.first['channel']).to eq('Trusted')
      expect(videos.first['link_image_url']).to eq('https://i.ytimg.com/vi/up1/hqdefault.jpg')
    end

    it 'resolves handles before deriving the uploads playlist' do
      described_class.new(api_key: 'test-key', personalities: ['@Trusted']).recent_uploads

      expect(HTTParty).to have_received(:get).with(
        described_class::PLAYLIST_ITEMS_URL,
        hash_including(query: hash_including(playlistId: 'UUresolved'))
      )
    end
  end

  context 'when the API returns off-topic results' do
    let(:search_payload) do
      {
        'items' => [
          { 'id' => { 'videoId' => 'fish1' },
            'snippet' => { 'title' => 'Wade Fishing for Redfish', 'description' => 'flats tactics' } },
          { 'id' => { 'videoId' => 'pop1' },
            'snippet' => { 'title' => 'Top 10 Pop Songs', 'description' => 'official music video' } }
        ]
      }
    end

    it 'keeps only the videos that actually read like fishing' do
      urls = fetcher.run.pluck('url')

      expect(urls).to include('https://www.youtube.com/watch?v=fish1')
      expect(urls).not_to include('https://www.youtube.com/watch?v=pop1')
    end
  end
end
