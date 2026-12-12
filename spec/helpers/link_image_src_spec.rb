# frozen_string_literal: true

require 'rails_helper'

# The link card's image URL is text from a third-party page. Rows unfurled
# before og:image was validated can hold anything, and image_tag raises for a
# name the asset pipeline does not know, which would take down every page
# that lists the post.
RSpec.describe 'Link card preview image', type: :helper do
  def card(link_image_url)
    post = build_stubbed(:post, link_url: 'https://blog.example.test/a', link_provider: 'web',
                                link_title: 'Title', link_image_url: link_image_url)
    render partial: 'posts/link', locals: { post: post }
    Nokogiri::HTML.fragment(rendered)
  end

  it 'shows an absolute http(s) image' do
    expect(card('https://blog.example.test/og.jpg').at_css('img')['src']).to eq('https://blog.example.test/og.jpg')
  end

  ['og.jpg', 'images/og.jpg', '/og.jpg', 'javascript:alert(1)', 'data:image/png;base64,AAAA', '//evil.example/x.png',
   'https://', ''].each do |value|
    it "renders the card without an image for #{value.inspect}" do
      doc = card(value)

      expect(doc.at_css('img')).to be_nil
      expect(doc.at_css('.m3-post-card__link-title').text).to eq('Title')
    end
  end
end
