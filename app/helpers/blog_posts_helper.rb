# frozen_string_literal: true

module BlogPostsHelper
  # rubocop:disable Metrics/MethodLength
  def markdown(text, strip_first_heading: false)
    # Strip first H1 heading if requested (to avoid duplicate titles)
    content = if strip_first_heading
                text.sub(/^#\s+.+$\n*/, '')
              else
                text
              end

    options = {
      filter_html: false,
      hard_wrap: true,
      link_attributes: { target: '_blank', rel: 'noopener' },
      space_after_headers: true,
      fenced_code_blocks: true
    }

    extensions = {
      autolink: true,
      superscript: true,
      disable_indented_code_blocks: true,
      tables: true
    }

    renderer = Redcarpet::Render::HTML.new(options)
    markdown_processor = Redcarpet::Markdown.new(renderer, extensions)

    markdown_processor.render(content).html_safe
  end
  # rubocop:enable Metrics/MethodLength
end
