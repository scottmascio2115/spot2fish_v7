# frozen_string_literal: true

xml.instruct!
xml.urlset xmlns: 'http://www.sitemaps.org/schemas/sitemap/0.9' do
  # Home page
  xml.url do
    xml.loc @base_url
    xml.lastmod Time.current.to_date.iso8601
    xml.changefreq 'daily'
    xml.priority 1.0
  end

  # Spots index (if publicly accessible)
  xml.url do
    xml.loc "#{@base_url}/spots"
    xml.lastmod Time.current.to_date.iso8601
    xml.changefreq 'weekly'
    xml.priority 0.7
  end
end
