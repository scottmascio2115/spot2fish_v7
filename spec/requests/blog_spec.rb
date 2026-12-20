# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Engineering blog' do
  let(:post_record) { BlogPost.published.first }

  it 'lists the published posts for a signed-out visitor' do
    get blog_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('<h1>Engineering Blog</h1>', post_record.title, blog_post_path(post_record.slug))
  end

  it 'shows a post with its four sections, images and structured data' do
    get blog_post_path(post_record.slug)
    expect(response).to have_http_status(:ok)
    page = response.parsed_body
    expect(page.at_css('h1').text).to eq(post_record.title)
    expect(page.css('.blog-post__body h2').map(&:text)).to eq(BlogPost::SECTIONS)
    expect(page.css('.blog-post__body img').pluck('src')).to all(start_with("/blog/#{post_record.slug}/"))
    expect(response.body).to include('"@type":"BlogPosting"')
    expect(page.at_css('link[rel=canonical]')['href']).to end_with(blog_post_path(post_record.slug))
  end

  it 'answers 404 for a post that does not exist' do
    get '/blog/no-such-post'
    expect(response).to have_http_status(:not_found)
  end

  it 'drops raw HTML from post Markdown' do
    markdown = "Hi <script>alert(1)</script> [x](javascript:alert(1))\n"
    html = ApplicationController.helpers.extend(BlogHelper).blog_markdown(markdown)
    expect(html).not_to include('<script', 'javascript:')
  end

  it 'is linked from the agentic flow page and listed in the sitemap' do
    get agentic_flow_path
    expect(response.body).to include(%(href="#{blog_path}"))
    get '/sitemap.xml'
    expect(response.body).to include(blog_url, *BlogPost.published.map { |post| blog_post_url(post.slug) })
  end
end
