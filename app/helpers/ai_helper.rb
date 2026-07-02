# frozen_string_literal: true

module AiHelper
  # Skipper replies in markdown (bold, bullet lists, the odd heading). Render
  # it as HTML for the chat bubble. Model output is untrusted: Redcarpet is
  # configured to drop raw HTML in the source, and we still sanitize the
  # rendered result down to a small allowlist — no links, images or scripts.
  ALLOWED_TAGS = %w[p br ul ol li strong em b i code pre blockquote h1 h2 h3 h4 h5 h6].freeze

  def skipper_markdown(content)
    html = markdown_renderer.render(content.to_s)
    sanitize(html, tags: ALLOWED_TAGS, attributes: [])
  end

  private

  def markdown_renderer
    @markdown_renderer ||= Redcarpet::Markdown.new(
      Redcarpet::Render::HTML.new(filter_html: true, no_images: true, no_links: true, no_styles: true),
      no_intra_emphasis: true,
      fenced_code_blocks: true,
      lists: true
    )
  end
end
