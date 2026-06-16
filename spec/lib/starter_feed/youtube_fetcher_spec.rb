# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StarterFeed::YoutubeFetcher do
  subject(:fetcher) { described_class.new(api_key: 'test-key', per_query: 2) }

  let(:payload) do
    {
      'items' => [
        {
          'id' => { 'videoId' => 'abc123' },
          'snippet' => {
            'title' => 'Snook on the Flats',
            'channelTitle' => 'Inshore TV',
            'thumbnails' => { 'high' => { 'url' => 'https://i.ytimg.com/vi/abc123/hqdefault.jpg' } }
          }
        }
      ]
    }
  end

  before do
    response = instance_double(HTTParty::Response, success?: true, parsed_response: payload)
    allow(HTTParty).to receive(:get).and_return(response)
  end

  it 'requires an API key' do
    expect { described_class.new(api_key: nil) }.to raise_error(ArgumentError)
  end

  it 'maps API results to canonical watch URLs shaped for videos.yml' do
    videos = fetcher.run

    video = videos.first
    expect(video['url']).to eq('https://www.youtube.com/watch?v=abc123')
    expect(video['title']).to eq('Snook on the Flats')
    expect(video['channel']).to eq('Inshore TV')
    expect(video['link_image_url']).to eq('https://i.ytimg.com/vi/abc123/hqdefault.jpg')
  end

  it 'requests only embeddable, safe-search videos' do
    fetcher.run

    expect(HTTParty).to have_received(:get).with(
      described_class::SEARCH_URL,
      hash_including(query: hash_including(type: 'video', videoEmbeddable: 'true', safeSearch: 'strict'))
    ).at_least(:once)
  end

  it 'de-duplicates videos returned for multiple persona queries' do
    expect(fetcher.run.map { |video| video['url'] }.uniq.size).to eq(fetcher.run.size)
  end

  context 'when the API returns off-topic results' do
    let(:payload) do
      {
        'items' => [
          { 'id' => { 'videoId' => 'fish1' },
            'snippet' => { 'title' => 'Wade Fishing for Redfish', 'description' => 'flats tactics',
                           'channelId' => 'UCangler' } },
          { 'id' => { 'videoId' => 'pop1' },
            'snippet' => { 'title' => 'Top 10 Pop Songs', 'description' => 'official music video',
                           'channelId' => 'UClabel' } }
        ]
      }
    end

    it 'keeps only the videos that actually read like fishing' do
      urls = fetcher.run.map { |video| video['url'] }

      expect(urls).to include('https://www.youtube.com/watch?v=fish1')
      expect(urls).not_to include('https://www.youtube.com/watch?v=pop1')
    end
  end

  context 'with a channel allowlist' do
    subject(:fetcher) { described_class.new(api_key: 'test-key', channel_ids: ['UCtrusted']) }

    let(:payload) do
      {
        'items' => [
          { 'id' => { 'videoId' => 'ok1' },
            'snippet' => { 'title' => 'Bass Fishing Basics', 'channelId' => 'UCtrusted' } },
          { 'id' => { 'videoId' => 'no1' },
            'snippet' => { 'title' => 'Bass Fishing Basics', 'channelId' => 'UCunknown' } }
        ]
      }
    end

    it 'keeps only videos from allowlisted channels' do
      urls = fetcher.run.map { |video| video['url'] }

      expect(urls).to eq(['https://www.youtube.com/watch?v=ok1'])
    end
  end
end
