# frozen_string_literal: true

# Renders blog post Markdown (content/blog/) as HTML. Raw HTML in the Markdown
# is dropped (filter_html) and the output is sanitized, so a post can only use
# Markdown: headings, lists, links, code and images.
module BlogHelper
  MARKDOWN_EXTENSIONS = { fenced_code_blocks: true, tables: true, autolink: true,
                          no_intra_emphasis: true, strikethrough: true }.freeze

  # Where an entry of the list or a step of a path goes: a post, or a page with
  # an address of its own (BlogPage).
  def blog_entry_path(entry) = entry.is_a?(BlogPage) ? entry.href : blog_post_path(entry.slug)

  # A letter and its score on /admin, for a BlogGrade or one of its categories.
  def blog_grade_chip(graded)
    tag.span("#{graded.letter} #{graded.score.floor}",
             class: ['admin-grades__chip', ('admin-grades__chip--below' unless graded.on_target?)])
  end

  SORT_LABELS = { 'newest' => 'Newest', 'oldest' => 'Oldest', 'views' => 'Most viewed' }.freeze

  # The /blog address for the current tag, search and sort with some of them
  # changed. Defaults are left out, so plain /blog is the only address for them.
  def blog_filter_path(**changes)
    filter = { tag: @tag, q: @query, sort: @sort }.merge(changes)
    filter[:sort] = nil if filter[:sort] == BlogPost::DEFAULT_SORT
    blog_path(filter.compact)
  end

  # Swaps only the post list, and keeps the address in step.
  BLOG_LIST_FRAME = { turbo_frame: 'blog_posts', turbo_action: 'advance' }.freeze

  # One segment of the /blog sort control.
  def blog_sort_link(sort)
    active = sort == @sort
    link_to SORT_LABELS.fetch(sort), blog_filter_path(sort:),
            class: ['m3-segmented__segment', { 'm3-segmented__segment--active': active }],
            aria: { current: ('true' if active) }, data: BLOG_LIST_FRAME
  end

  # One chip of the /blog tag filter; nil is "All".
  def blog_tag_filter(tag)
    active = tag == @tag
    link_to blog_filter_path(tag:), class: ['m3-chip blog-tag', { 'm3-chip--primary': active }],
                                    aria: { current: ('true' if active) }, data: BLOG_LIST_FRAME do
      tag ? safe_join([BlogPost::TAGS.fetch(tag), content_tag(:span, @tag_counts[tag])], ' ') : 'All'
    end
  end

  # "2 posts tagged Testing matching “back”"
  def blog_results_label(count)
    [count.zero? ? 'No posts' : pluralize(count, 'post'),
     ("tagged #{BlogPost::TAGS.fetch(@tag)}" if @tag),
     ("matching “#{@query}”" if @query)].compact.join(' ')
  end

  # Read out by blog_list_controller.js: "2 posts tagged Testing, sorted by Newest".
  def blog_list_announcement(count) = "#{blog_results_label(count)}, sorted by #{SORT_LABELS.fetch(@sort)}"

  # Redcarpet's HTML, except that a post's image links to its own file (the
  # text in a diagram is too small to read at a phone's width) and carries its
  # size, so the text below doesn't jump when it loads.
  class PostRenderer < Redcarpet::Render::HTML
    def image(link, _title, alt)
      width, height = BlogPost.image_size(link)
      image = ActionController::Base.helpers.tag.img(src: link, alt:, width:, height:)
      return image unless width

      %(<a href="#{ERB::Util.html_escape(link)}" class="blog-image">#{image}<span>Open full size</span></a>)
    end
  end

  def blog_markdown(text)
    renderer = PostRenderer.new(filter_html: true, with_toc_data: true, link_attributes: { rel: 'noopener' })
    html = Redcarpet::Markdown.new(renderer, MARKDOWN_EXTENSIONS).render(text.to_s)
    sanitize(html, tags: %w[h2 h3 h4 p ul ol li a strong em code pre blockquote img table thead tbody tr th td hr del
                            span],
                   attributes: %w[href src alt title id rel class width height])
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
