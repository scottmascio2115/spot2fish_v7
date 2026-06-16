# frozen_string_literal: true

# Value object that classifies a post's link URL into a provider and, for the
# allowlisted video hosts, produces a safe privacy-friendly embed URL.
# Only http(s) URLs are accepted; everything else is rejected upstream by Post.
class EmbeddableLink
  YOUTUBE_HOSTS = %w[youtube.com www.youtube.com m.youtube.com youtu.be].freeze
  VIMEO_HOSTS   = %w[vimeo.com www.vimeo.com player.vimeo.com].freeze

  def initialize(url)
    @url = url.to_s
    @uri = parse(@url)
  end

  def valid?
    @uri.is_a?(URI::HTTP) && @uri.host.present?
  end

  # 'youtube' | 'vimeo' | 'web' | nil (when blank/invalid)
  def provider
    return unless valid?
    return 'youtube' if YOUTUBE_HOSTS.include?(host)
    return 'vimeo' if VIMEO_HOSTS.include?(host)

    'web'
  end

  def video?
    %w[youtube vimeo].include?(provider)
  end

  # Embed URL for the allowlisted video providers, or nil.
  def embed_url
    case provider
    when 'youtube' then youtube_embed_url
    when 'vimeo' then vimeo_embed_url
    end
  end

  private

  def host
    @uri.host&.downcase
  end

  def youtube_embed_url
    id = youtube_id
    "https://www.youtube-nocookie.com/embed/#{id}" if id.present?
  end

  def youtube_id
    if host == 'youtu.be'
      @uri.path.delete_prefix('/').presence
    else
      Rack::Utils.parse_query(@uri.query)['v'].presence
    end
  end

  def vimeo_embed_url
    id = @uri.path[%r{/(\d+)}, 1]
    "https://player.vimeo.com/video/#{id}" if id.present?
  end

  def parse(url)
    URI.parse(url)
  rescue URI::InvalidURIError
    nil
  end
end
