# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PostsHelper, type: :helper do
  describe '#linkify' do
    it 'turns a bare url into a safe external link' do
      html = helper.linkify('See https://example.com/x for more')
      expect(html).to include('href="https://example.com/x"')
      expect(html).to include('rel="noopener noreferrer nofollow"')
      expect(html).to include('target="_blank"')
    end

    it 'escapes html in the surrounding text to prevent XSS' do
      html = helper.linkify('<script>alert(1)</script> https://example.com')
      expect(html).to include('&lt;script&gt;')
      expect(html).not_to include('<script>')
    end

    it 'preserves ampersands in the link href and text' do
      html = helper.linkify('https://example.com/x?a=1&b=2')
      expect(html).to include('href="https://example.com/x?a=1&amp;b=2"')
    end

    it 'returns a blank safe string for blank input' do
      expect(helper.linkify(nil)).to eq('')
      expect(helper.linkify(nil)).to be_html_safe
    end
  end

  describe '#link_host' do
    it 'returns the host for a valid url' do
      expect(helper.link_host('https://www.youtube.com/watch?v=x')).to eq('www.youtube.com')
    end

    it 'falls back to the raw string for an unparseable url' do
      expect(helper.link_host('::not a url::')).to eq('::not a url::')
    end
  end
end
