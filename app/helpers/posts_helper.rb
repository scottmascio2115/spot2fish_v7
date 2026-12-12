# frozen_string_literal: true

module PostsHelper
  URL_PATTERN = %r{https?://[^\s<]+[^\s<.,:;"')\]]}

  # Renders post body text: HTML-escapes the content, turns bare http(s) URLs
  # into safe external links, then preserves line breaks via simple_format.
  # Non-URL segments are escaped from the raw text and URLs are built from the
  # raw match, so user text can never inject markup and hrefs stay intact.
  def linkify(text)
    return ''.html_safe if text.blank?

    simple_format(safe_join(link_segments(text.to_s)), {}, sanitize: false)
  end

  # Splits text into alternating escaped-text and safe-link segments.
  def link_segments(text)
    pieces = []
    last_index = 0
    text.scan(URL_PATTERN) do
      match = Regexp.last_match
      pieces << ERB::Util.html_escape(text[last_index...match.begin(0)])
      pieces << link_to(match[0], match[0], target: '_blank', rel: 'noopener noreferrer nofollow')
      last_index = match.end(0)
    end
    pieces << ERB::Util.html_escape(text[last_index..])
  end

  # The link card's preview image, or nil. The URL came from somebody else's
  # web page (og:image), so it is only ever used when it is an absolute
  # http(s) URL: image_tag would hand anything else to the asset pipeline,
  # which raises for a name it does not know.
  def link_image_src(post)
    url = post.link_image_url.to_s.strip
    url if url.match?(%r{\Ahttps?://[^\s/]}i)
  end

  # Display host for a link card (e.g. "youtube.com"), or the raw URL on parse failure.
  def link_host(url)
    URI.parse(url).host || url
  rescue URI::InvalidURIError
    url
  end
end
