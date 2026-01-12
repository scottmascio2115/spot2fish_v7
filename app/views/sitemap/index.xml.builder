# frozen_string_literal: true

xml.instruct!
# rubocop:disable Metrics/BlockLength
xml.urlset xmlns: 'http://www.sitemaps.org/schemas/sitemap/0.9' do
  # Home page
  xml.url do
    xml.loc @base_url
    xml.lastmod Time.current.to_date.iso8601
    xml.changefreq 'daily'
    xml.priority 1.0
  end

  # Blog index
  xml.url do
    xml.loc "#{@base_url}/blog"
    xml.lastmod @blog_posts.first&.published_date&.iso8601 || Time.current.to_date.iso8601
    xml.changefreq 'weekly'
    xml.priority 0.9
  end

  # Individual blog posts
  @blog_posts.each do |blog_post|
    xml.url do
      xml.loc "#{@base_url}/blog/#{blog_post.slug}"
      xml.lastmod blog_post.published_date.iso8601
      xml.changefreq 'monthly'
      xml.priority 0.8
    end
  end

  # Spots index (if publicly accessible)
  xml.url do
    xml.loc "#{@base_url}/spots"
    xml.lastmod Time.current.to_date.iso8601
    xml.changefreq 'weekly'
    xml.priority 0.7
  end
end
# rubocop:enable Metrics/BlockLength
