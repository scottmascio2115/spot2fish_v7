# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Engineering blog' do
  let(:post_record) { BlogPost.published.first }

  # Where an entry of the list or a path goes: a post, or a page of its own.
  def address(entry) = entry.is_a?(BlogPage) ? entry.href : blog_post_path(entry.slug)

  it 'lists the published posts for a signed-out visitor' do
    get blog_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('<h1>Engineering Blog</h1>', ERB::Util.html_escape(post_record.title),
                                     blog_post_path(post_record.slug))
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

  it 'shows the tags of every post right after its text, not above it' do
    BlogPost.published.each do |post|
      get blog_post_path(post.slug)
      page = response.parsed_body
      expect(page.css('.blog-post__header .blog-tags')).to be_empty
      expect(page.css('.blog-post__body + .blog-tags a').map(&:text)).to eq(BlogPost::TAGS.values_at(*post.tags))
    end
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

  # Tracked "dynamic", not "reload": one tracked "reload" on some pages only would
  # make every Turbo visit into or out of the blog a second, full page load.
  it 'links its own stylesheet, on the web and in the app' do
    browsers = [{}, { 'User-Agent' => 'Turbo Native iOS' }]
    browsers.product([blog_path, blog_post_path(post_record.slug)]).each do |headers, path|
      get path, headers: headers
      sheets = response.parsed_body.css('head link[rel=stylesheet]')
      expect(sheets.pluck('href')).to match([%r{/application-}, %r{/blog-}])
      expect(sheets.pluck('data-turbo-track')).to eq(%w[reload dynamic])
    end

    get faq_path
    expect(response.parsed_body.css('link[rel=stylesheet]').pluck('href')).to match([%r{/application-}])
    expect(Rails.application.assets['application.css'].to_s).not_to include('.blog-')
  end

  it 'is linked from the agentic flow page and listed in the sitemap' do
    get agentic_flow_path
    expect(response.body).to include(%(href="#{blog_path}"))
    get '/sitemap.xml'
    expect(response.body).to include(blog_url, *BlogPost.published.map { |post| blog_post_url(post.slug) })
  end

  describe 'sorting the index' do
    let(:newest) { BlogPost.entries.map { |entry| address(entry) } }

    def listed = response.parsed_body.css('.blog-list__title a').pluck('href')
    def active_sort = response.parsed_body.css('.blog-sort [aria-current]').map { |link| link.text.strip }

    it 'offers newest (the default, at plain /blog), oldest and most viewed' do
      get blog_path
      links = response.parsed_body.css('.blog-sort a').to_h { |link| [link.text.strip, link['href']] }
      expect(links).to eq('Newest' => '/blog', 'Oldest' => '/blog?sort=oldest', 'Most viewed' => '/blog?sort=views')
      expect(listed).to eq(newest)
      expect(active_sort).to eq(['Newest'])
    end

    it 'lists the oldest first, with /blog still the canonical address' do
      get blog_path(sort: 'oldest')
      expect(listed).to eq(newest.reverse)
      expect(active_sort).to eq(['Oldest'])
      expect(response.parsed_body.at_css('link[rel=canonical]')['href']).to eq(blog_url)
    end

    it 'lists the most viewed first without printing counts below the threshold' do
      rows = Array.new(30) do |i|
        { page: BlogPost.entries.last.view_key, viewed_on: Time.zone.today, visitor_digest: format('%064x', i),
          created_at: Time.current }
      end
      BlogPageView.insert_all(rows)

      get blog_path(sort: 'views')
      expect(listed).to eq([newest.last, agentic_flow_path, *(newest[0..-2] - [agentic_flow_path])])
      expect(active_sort).to eq(['Most viewed'])
      expect(response.parsed_body.css('.blog-views')).to be_empty
    end

    it 'falls back to newest for an unknown or malformed sort' do
      ['/blog?sort=nope', '/blog?sort[]=oldest', '/blog?sort[a]=views'].each do |path|
        get path
        expect(listed).to eq(newest)
        expect(active_sort).to eq(['Newest'])
      end
    end
  end

  describe 'finding a post' do
    def page = response.parsed_body
    def listed = page.css('.blog-list__title a').pluck('href')

    it 'filters by tag, keeping the search and the sort in the links' do
      tag = post_record.tags.first
      get blog_path(tag:, sort: 'oldest')

      tagged = BlogPost.entries.select { |entry| entry.tags.include?(tag) }
      expect(listed).to eq(tagged.reverse.map { |entry| address(entry) })
      expect(page.at_css('nav.blog-tags [aria-current]').text).to include(BlogPost::TAGS.fetch(tag))
      expect(page.css('.blog-sort a').pluck('href')).to all(include("tag=#{tag}"))
      expect(page.at_css('.blog-find input[name=tag]')['value']).to eq(tag)
      expect(page.at_css('link[rel=canonical]')['href']).to eq(blog_url)
    end

    it 'offers only tags that something listed has, with how many' do
      get blog_path
      counts = BlogPost.entries.flat_map(&:tags).tally
      labels = page.css('nav.blog-tags a').map { |link| link.text.squish }
      expect(labels).to eq(['All', *BlogPost::TAGS.filter_map { |tag, name| "#{name} #{counts[tag]}" if counts[tag] }])
    end

    it 'searches the summary, the tag names and the text too' do
      record = BlogPost.published.last
      word = (record.body.downcase.scan(/[a-z]{6,}/) - record.title.downcase.split).first
      [record.summary, BlogPost::TAGS.fetch(record.tags.first), word].each do |query|
        get blog_path(q: query.first(100))
        expect(listed).to include(blog_post_path(record.slug))
      end
    end

    it 'searches titles' do
      get blog_path(q: post_record.title.upcase)
      expect(listed).to eq([blog_post_path(post_record.slug)])
      expect(page.at_css('.blog-find input[type=search]')['value']).to eq(post_record.title.upcase)
    end

    it 'says so when nothing matches, escapes the search and offers the way back' do
      get blog_path(q: '<b>trout</b>')
      expect(listed).to be_empty
      expect(page.at_css('.blog-results').text).to include('No posts', '<b>trout</b>')
      expect(page.at_css('.blog-results a')['href']).to eq('/blog')
    end

    it 'ignores an unknown tag and malformed filters' do
      ['/blog?tag=nope', '/blog?tag[]=testing', '/blog?q[a]=x', '/blog?q=%20'].each do |url|
        get url
        expect(response).to have_http_status(:ok)
        expect(listed).to eq(BlogPost.entries.map { |entry| address(entry) })
      end
    end
  end

  it 'links the newest entry at the top, whatever the list below is filtered by' do
    get blog_path(sort: 'oldest', q: 'nothing matches this')
    expect(response.parsed_body.at_css('.blog-latest a')['href']).to eq(address(BlogPost.entries.first))
  end

  it 'says who writes it, with a photo no larger than stays sharp' do
    { blog_path => '.career-card', career_change_path => '.blog-about' }.each do |path, holder|
      get path
      about = response.parsed_body.at_css('.blog-about')
      expect(about.text).to include('Scott Mascio is', 'Director of Software Engineering', '$165 million')
      photos = response.parsed_body.css('img[src*="scott-mascio"]')
      expect(photos.map { |photo| photo.ancestors(holder).size }).to eq([1])
      expect(BlogPost.image_size(photos.first['src']).min).to be >= photos.first['width'].to_i * 2
    end
  end

  it 'opens with the career story, and keeps the rest of who he is one tap away' do
    get blog_path
    sections = response.parsed_body.css('.career-card, .blog-about, .blog-paths, .blog-find')
    expect(sections.pluck('class')).to eq(%w[career-card blog-about blog-paths blog-find])
    fold = response.parsed_body.at_css('.blog-about details')
    expect(fold['open']).to be_nil
    expect(fold.text).to include('More about Scott', 'CoverMyMeds')
  end

  it 'links each image of a post to its full size and reserves its space' do
    BlogPost.published.each do |record|
      get blog_post_path(record.slug)
      images = response.parsed_body.css('.blog-post__body img')
      expect(images.map { |image| image.parent['href'] }).to eq(images.pluck('src'))
      expect(images.map { |image| [image['width'], image['height']].map(&:to_i) })
        .to eq(images.map { |image| BlogPost.image_size(image['src']) })
      expect(images.pluck('width')).to all(match(/\A[1-9]\d+\z/))
    end
  end

  it 'leaves an image it does not host unlinked and escapes its text' do
    html = ApplicationController.helpers.extend(BlogHelper).blog_markdown('![a "b" <i>](https://example.com/x.jpg)')
    expect(html).to include('<img src="https://example.com/x.jpg"')
    expect(html).not_to include('blog-image', '<i>')
  end

  # Scott, 2026-12-27: the page stays as it is, and the blog lists it.
  describe 'the agentic flow page' do
    let(:flow) { BlogPage.all.find { |page| page.href == agentic_flow_path } }

    it 'is in the list with its title, summary and tags, and links to the page itself' do
      get blog_path
      item = response.parsed_body.css('.blog-list__item').find { |node| node.at_css("a[href='#{agentic_flow_path}']") }
      expect(item.at_css('.blog-list__title').text).to eq(flow.title)
      expect(item.at_css('.blog-list__summary').text).to eq(flow.summary)
      expect(item.css('.blog-tags a').map(&:text)).to eq(BlogPost::TAGS.values_at(*flow.tags))
    end

    it 'has one address, not a second one under /blog' do
      get blog_post_path(flow.slug)
      expect(response).to have_http_status(:not_found)
      get '/sitemap.xml'
      expect(response.body.scan(agentic_flow_path).size).to eq(1)
    end

    it 'shows its own view count in the list from the threshold' do
      rows = Array.new(BlogPageView::PUBLIC_THRESHOLD - 20) do |i|
        { page: BlogPageView::AGENTIC_FLOW, viewed_on: Time.zone.today, visitor_digest: format('%064x', i),
          created_at: Time.current }
      end
      BlogPageView.insert_all(rows)
      get blog_path
      expect(response.parsed_body.css('.blog-views').map { |node| node.text.strip }).to eq(['100 views'])
    end

    it 'is the last step of one learning path, and the step before points at it' do
      path = BlogPath.published.find { |item| item.include?(flow) }
      expect(path.after(flow)).to be_nil

      get blog_post_path(path.posts[-2].slug)
      following = response.parsed_body.at_css('.blog-next p:last-child')
      expect(following.text.squish).to eq("Next: #{flow.title}")
      expect(following.at_css('a')['href']).to eq(agentic_flow_path)
    end

    it 'takes about as long to read as the list says' do
      get agentic_flow_path
      article = response.parsed_body.at_css('article.af')
      article.css('script, style, svg').remove
      expect(flow.minutes).to be_within(3).of(article.text.split.size / BlogPost::WORDS_PER_MINUTE)
    end
  end

  describe 'learning paths' do
    let(:path) { BlogPath.published.first }

    it 'lists each path on the index' do
      get blog_path
      links = response.parsed_body.css('.blog-path-card h3 a').pluck('href')
      expect(links).to eq(BlogPath.published.map { |item| blog_learning_path_path(item.slug) })
      cards = response.parsed_body.css('.blog-path-card')
      expect(cards.map { |card| card.at_css('.blog-path-icon').text }).to eq(BlogPath.published.map(&:icon))
      expect(cards.map { |card| card.at_css('p').text }).to eq(BlogPath.published.map(&:teaser))
    end

    it 'opens the page of a path, with its full description, from the "more..." button' do
      get blog_path
      more = response.parsed_body.css('.blog-path-card .m3-btn').first
      expect(more.text).to eq("more... about #{path.title}")
      get more['href']
      expect(response.parsed_body.at_css('.blog-post__summary').text).to eq(path.description)
    end

    it 'shows the posts of a path in reading order, and is in the sitemap' do
      get blog_learning_path_path(path.slug)
      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.at_css('h1').text).to eq(path.title)
      expect(page.css('.blog-steps a').pluck('href')).to eq(path.posts.map { |entry| address(entry) })
      expect(page.at_css('link[rel=canonical]')['href']).to eq(blog_learning_path_url(path.slug))
      get '/sitemap.xml'
      expect(response.body).to include(blog_learning_path_url(path.slug))
    end

    it 'never names an unpublished post, and says more is on the way' do
      draft = BlogPost.new(path: 'x.md', body: '', meta: { 'slug' => 'secret-draft', 'title' => 'Secret draft',
                                                           'date' => '2026-12-01', 'published' => false })
      allow(BlogPost).to receive(:all).and_return([*BlogPost.all, draft])
      item = BlogPath.new('slug' => 'p', 'title' => 'P', 'summary' => 's', 'icon' => 'bolt',
                          'description' => 'd',
                          'posts' => [*BlogPost.published.first(2).map(&:slug), 'secret-draft'])
      allow(BlogPath).to receive(:all).and_return([item])

      get blog_learning_path_path('p')
      expect(response.body).to include('More posts are on the way')
      expect(response.body).not_to include('Secret draft', 'secret-draft')
    end

    it 'points a reader at the next post of the path' do
      get blog_post_path(path.posts.first.slug)
      footer = response.parsed_body.at_css('.blog-next')
      expect(footer.css('a').pluck('href')).to include(blog_learning_path_path(path.slug),
                                                       blog_post_path(path.posts.second.slug))
    end

    it 'offers another path after the last step, and to a post in no path' do
      other, path = BlogPath.published.partition { |item| item.posts.last.is_a?(BlogPage) }.map(&:first)
      get blog_post_path(path.posts.last.slug)
      expect(response.parsed_body.css('.blog-next a').pluck('href')).to include(blog_learning_path_path(other.slug))

      allow(BlogPath).to receive(:published).and_return([other])
      get blog_post_path(path.posts.first.slug)
      expect(response.parsed_body.css('.blog-next a').pluck('href')).to eq([blog_learning_path_path(other.slug)])
    end

    it 'answers 404 for an unknown path' do
      get '/blog/paths/nope'
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'view counts' do
    let(:browser) { 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Safari/605.1.15' }
    let(:headers) { { 'User-Agent' => browser } }

    def beacon_url = response.parsed_body.at_css('[data-controller="blog-view"]')['data-blog-view-url-value']

    def seed_views(page, count)
      rows = Array.new(count) do |i|
        { page:, viewed_on: Time.zone.today, visitor_digest: format('%064x', i), created_at: Time.current }
      end
      BlogPageView.insert_all(rows)
    end

    it 'counts a signed-out reader once a day on a post and on the index, with no CSRF token' do
      expect do
        2.times { post(blog_post_views_path(post_record.slug), headers:) }
        post(blog_views_path, headers:)
      end.to change(BlogPageView, :count).by(2)
      expect(response).to have_http_status(:no_content)
      expect(BlogPageView.group(:page).count).to eq(post_record.slug => 1, BlogPageView::INDEX => 1)
    end

    it 'does not count bots, admins or readers who ask not to be tracked' do
      post blog_post_views_path(post_record.slug), headers: { 'User-Agent' => 'Googlebot/2.1' }
      post blog_post_views_path(post_record.slug), headers: headers.merge('DNT' => '1')
      post blog_post_views_path(post_record.slug), headers: headers.merge('Sec-GPC' => '1')
      sign_in create(:user, :admin)
      post(blog_post_views_path(post_record.slug), headers:)

      expect(response).to have_http_status(:no_content)
      expect(BlogPageView.count).to eq(0)
    end

    it 'answers 404 and stores nothing for a post that does not exist' do
      post('/blog/no-such-post/views', headers:)
      expect(response).to have_http_status(:not_found)
      expect(BlogPageView.count).to eq(0)
    end

    it 'wires the beacon into the index and the post' do
      get blog_path
      expect(beacon_url).to eq(blog_views_path)
      get blog_post_path(post_record.slug)
      expect(beacon_url).to eq(blog_post_views_path(post_record.slug))
    end

    it 'hides a post count below the threshold' do
      seed_views(post_record.slug, BlogPageView::PUBLIC_THRESHOLD - 1)
      get blog_path
      expect(response.parsed_body.css('.blog-views')).to be_empty
      get blog_post_path(post_record.slug)
      expect(response.parsed_body.css('.blog-views')).to be_empty
    end

    it 'shows a post count under its title on the index and the post from the threshold' do
      seed_views(post_record.slug, 1_234)
      get blog_path
      expect(response.parsed_body.css('.blog-views').map { |node| node.text.strip }).to eq(['1,234 views'])
      get blog_post_path(post_record.slug)
      expect(response.parsed_body.at_css('.blog-post__header .blog-views').text).to eq('1,234 views')
    end

    it 'never shows the index count publicly' do
      seed_views(BlogPageView::INDEX, 500)
      get blog_path
      expect(response.parsed_body.css('.blog-views')).to be_empty
    end

    context 'with Rack::Attack counting' do
      include_context 'at the start of a throttle window'

      # Rack::Attack counts in Rails.cache, a :null_store in test: give this
      # example its own memory store and put the original back afterwards.
      around do |example|
        original = Rack::Attack.cache.store
        Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
        example.run
      ensure
        Rack::Attack.cache.store = original
      end

      it '429s the 31st beacon in a minute from one address and stores nothing' do
        30.times do
          post(blog_post_views_path(post_record.slug), headers:)
          expect(response).to have_http_status(:no_content)
        end
        expect(BlogPageView.group(:page).count).to eq(post_record.slug => 1)

        # The index has not been counted for this reader yet, so had the beacon
        # reached the app it would have stored a row.
        expect { post(blog_views_path, headers:) }.not_to change(BlogPageView, :count)

        expect(response).to have_http_status(:too_many_requests)
        expect(request.env['rack.attack.matched']).to eq('blog_views/ip')
      end
    end
  end
end
