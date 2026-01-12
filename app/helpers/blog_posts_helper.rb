# frozen_string_literal: true

module BlogPostsHelper
  def markdown(text)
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

    markdown_processor.render(text).html_safe
  end
end
