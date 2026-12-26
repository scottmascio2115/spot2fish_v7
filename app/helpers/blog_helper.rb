# frozen_string_literal: true

# Renders blog post Markdown (content/blog/) as HTML. Raw HTML in the Markdown
# is dropped (filter_html) and the output is sanitized, so a post can only use
# Markdown: headings, lists, links, code and images.
module BlogHelper
  MARKDOWN_EXTENSIONS = { fenced_code_blocks: true, tables: true, autolink: true,
                          no_intra_emphasis: true, strikethrough: true }.freeze

  SORT_LABELS = { 'newest' => 'Newest', 'oldest' => 'Oldest', 'views' => 'Most viewed' }.freeze

  # One segment of the /blog sort control. The default order links to plain
  # /blog, so there is one address for it.
  def blog_sort_link(sort, current)
    active = sort == current
    link_to SORT_LABELS.fetch(sort), blog_path(sort: (sort unless sort == BlogPost::DEFAULT_SORT)),
            class: ['m3-segmented__segment', { 'm3-segmented__segment--active': active }],
            aria: { current: ('true' if active) }
  end

  def blog_markdown(text)
    renderer = Redcarpet::Render::HTML.new(filter_html: true, with_toc_data: true, link_attributes: { rel: 'noopener' })
    html = Redcarpet::Markdown.new(renderer, MARKDOWN_EXTENSIONS).render(text.to_s)
    sanitize(html, tags: %w[h2 h3 h4 p ul ol li a strong em code pre blockquote img table thead tbody tr th td hr del],
                   attributes: %w[href src alt title id rel])
  end

  # "1,234 views" for a post or /agentic-flow past BlogPageView::PUBLIC_THRESHOLD, else nil.
  def blog_view_count(total)
    count = BlogPageView.public_count(total)
    count && "#{number_with_delimiter(count)} views"
  end

  def blog_post_schema(post)
    blog_post_base_schema(post).merge(
      author: { '@type': 'Person', name: 'Scott Mascio', url: AgenticFlowsHelper::LINKEDIN_URL },
      publisher: { '@type': 'Organization', name: 'Spot2Fish', url: root_url },
      image: post.cover && "#{root_url.chomp('/')}#{post.cover}"
    ).compact
  end

  private

  def blog_post_base_schema(post)
    {
      '@context': 'https://schema.org',
      '@type': 'BlogPosting',
      headline: post.title,
      description: post.summary,
      datePublished: post.date.iso8601,
      mainEntityOfPage: blog_post_url(post.slug)
    }
  end
end
