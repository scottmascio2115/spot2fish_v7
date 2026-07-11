# frozen_string_literal: true

module StarterFeed
  # Shapes YouTube API snippets into the videos.yml row format and applies the
  # keyword relevance gate. Mixed into YoutubeFetcher (both its search and
  # uploads-playlist modes go through the same filter); expects the includer to
  # provide #log.
  module VideoResults
    # A result is kept only if its title/description actually reads like fishing.
    FISHING_TERMS = /\b(fish(ing|erman|ermen)?|angl(er|ing)|catch|tackle|bait|lure|reel|rod|
      cast(ing)?|trout|bass|redfish|snook|tarpon|salmon|steelhead|walleye|crappie|catfish|
      flounder|halibut|inshore|offshore|surfcast|jig|fly[\s-]?fishing|saltwater|freshwater)\b/ix

    private

    def build_video(snippet, video_id)
      return if video_id.blank?
      return unless fishing_related?(snippet)

      {
        'url' => "https://www.youtube.com/watch?v=#{video_id}",
        'title' => snippet['title'],
        'channel' => snippet['channelTitle'],
        'link_image_url' => snippet.dig('thumbnails', 'high', 'url')
      }.compact
    end

    def fishing_related?(snippet)
      text = "#{snippet['title']} #{snippet['description']}"
      return true if text.match?(FISHING_TERMS)

      log("  Dropped off-topic result: #{snippet['title'].inspect}")
      false
    end
  end
end
