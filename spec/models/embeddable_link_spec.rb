# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EmbeddableLink do
  describe '#provider and #embed_url' do
    it 'recognizes a youtu.be short link' do
      link = described_class.new('https://youtu.be/dQw4w9WgXcQ')
      expect(link.provider).to eq('youtube')
      expect(link.embed_url).to eq('https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ')
    end

    it 'recognizes a full youtube watch link' do
      link = described_class.new('https://www.youtube.com/watch?v=abc123&t=10s')
      expect(link.provider).to eq('youtube')
      expect(link.embed_url).to eq('https://www.youtube-nocookie.com/embed/abc123')
    end

    it 'recognizes a youtube shorts link' do
      link = described_class.new('https://www.youtube.com/shorts/7nkZ6WE4AKg')
      expect(link.provider).to eq('youtube')
      expect(link.video?).to be(true)
      expect(link.embed_url).to eq('https://www.youtube-nocookie.com/embed/7nkZ6WE4AKg')
    end

    it 'recognizes other path-based youtube links (embed, live, v)' do
      %w[embed live v].each do |prefix|
        link = described_class.new("https://www.youtube.com/#{prefix}/7nkZ6WE4AKg")
        expect(link.embed_url).to eq('https://www.youtube-nocookie.com/embed/7nkZ6WE4AKg')
      end
    end

    it 'ignores a youtube path it cannot extract an id from' do
      link = described_class.new('https://www.youtube.com/results?search_query=fishing')
      expect(link.provider).to eq('youtube')
      expect(link.embed_url).to be_nil
    end

    it 'recognizes a vimeo link' do
      link = described_class.new('https://vimeo.com/123456789')
      expect(link.provider).to eq('vimeo')
      expect(link.embed_url).to eq('https://player.vimeo.com/video/123456789?dnt=1')
    end

    it 'asks for no tracking on a vimeo player link too, whatever its own query says' do
      link = described_class.new('https://player.vimeo.com/video/123456789?dnt=0&autoplay=1')
      expect(link.provider).to eq('vimeo')
      expect(link.embed_url).to eq('https://player.vimeo.com/video/123456789?dnt=1')
    end

    it 'ignores a vimeo path it cannot extract an id from' do
      link = described_class.new('https://vimeo.com/categories/sports')
      expect(link.provider).to eq('vimeo')
      expect(link.embed_url).to be_nil
    end

    it 'treats other http links as web with no embed' do
      link = described_class.new('https://example.com/blog/post')
      expect(link.provider).to eq('web')
      expect(link.embed_url).to be_nil
      expect(link.video?).to be(false)
    end
  end

  describe '#valid?' do
    it 'rejects non-http schemes' do
      expect(described_class.new('javascript:alert(1)')).not_to be_valid
      expect(described_class.new('ftp://example.com').valid?).to be(false)
    end

    it 'rejects blank and malformed urls' do
      expect(described_class.new('').valid?).to be(false)
      expect(described_class.new('http://').valid?).to be(false)
    end

    it 'accepts a well-formed https url' do
      expect(described_class.new('https://example.com')).to be_valid
    end
  end
end
