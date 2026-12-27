# frozen_string_literal: true

require 'rails_helper'

# VideoResults shapes YouTube snippets into videos.yml rows and drops results
# that do not read like fishing. Exercised here through a bare includer that
# records its #log calls, as YoutubeFetcher provides #log in production.
RSpec.describe StarterFeed::VideoResults do
  let(:includer) do
    Class.new do
      include StarterFeed::VideoResults

      attr_reader :logged

      def initialize
        @logged = []
      end

      def shape(snippet, video_id) = build_video(snippet, video_id)

      private

      def log(message)
        @logged << message
      end
    end
  end
  let(:results) { includer.new }

  it 'keeps fishing snippets, drops off-topic ones and blank ids' do
    full = {
      'title' => 'Snook on the flats', 'channelTitle' => 'Inshore TV',
      'thumbnails' => { 'high' => { 'url' => 'https://i.ytimg.com/vi/abc123/hqdefault.jpg' } }
    }
    expect(results.shape(full, 'abc123')).to eq(
      'url' => 'https://www.youtube.com/watch?v=abc123', 'title' => 'Snook on the flats',
      'channel' => 'Inshore TV', 'link_image_url' => 'https://i.ytimg.com/vi/abc123/hqdefault.jpg'
    )

    # Fishing only in the description still counts; missing fields are dropped.
    sparse = { 'title' => 'Sunday on the water', 'description' => 'Fly fishing the Madison' }
    expect(results.shape(sparse, 'def456'))
      .to eq('url' => 'https://www.youtube.com/watch?v=def456', 'title' => 'Sunday on the water')

    off_topic = { 'title' => 'Best pizza in town', 'description' => 'Cooking at home' }
    expect(results.shape(off_topic, 'ghi789')).to be_nil
    expect(results.logged).to eq(['  Dropped off-topic result: "Best pizza in town"'])

    expect(results.shape(full, '')).to be_nil
    expect(results.shape(full, nil)).to be_nil
    expect(results.logged.size).to eq(1)
  end

  it 'matches whole words only' do
    # "bassoon" and "rodeo" contain fishing terms but are not about fishing.
    expect(results.shape({ 'title' => 'Bassoon rodeo recital' }, 'x1')).to be_nil
  end
end
