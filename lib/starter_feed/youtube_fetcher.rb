# frozen_string_literal: true

module StarterFeed
  # Fetches real, embeddable fishing videos from the YouTube Data API v3 and
  # returns rows shaped for db/data/starter_feed/videos.yml. The result is cached
  # to that file by the `starter_feed:fetch_videos` rake task so the backfill
  # never needs a live key.
  #
  # Source of videos (in order of preference):
  #   1. a curated list of trusted fishing personalities (channel handles) — videos
  #      are pulled directly from those channels, a mix of their latest uploads and
  #      most popular videos, so content comes only from creators you vouch for;
  #   2. otherwise, a keyword search of each persona's youtube_query (accounts.yml).
  # Either way a keyword relevance filter (FISHING_TERMS) and safeSearch=strict are
  # applied, and the committed videos.yml is the final human-review gate.
  #
  # We link to the canonical watch URL — Spot2Fish embeds YouTube's own player
  # (attribution back to source), it does not rehost the video.
  class YoutubeFetcher
    SEARCH_URL = 'https://www.googleapis.com/youtube/v3/search'
    CHANNELS_URL = 'https://www.googleapis.com/youtube/v3/channels'
    CHANNEL_ID = /\AUC[A-Za-z0-9_-]{22}\z/ # a YouTube channel id, usable directly
    DATA_DIR = Rails.root.join('db/data/starter_feed')
    PER_CHANNEL = 3
    ORDERS = %w[date viewCount].freeze # "mix": recent uploads + greatest hits
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 5

    # A result is kept only if its title/description actually reads like fishing.
    FISHING_TERMS = /\b(fish(ing|erman|ermen)?|angl(er|ing)|catch|tackle|bait|lure|reel|rod|
      cast(ing)?|trout|bass|redfish|snook|tarpon|salmon|steelhead|walleye|crappie|catfish|
      flounder|halibut|inshore|offshore|surfcast|jig|fly[\s-]?fishing|saltwater|freshwater)\b/ix

    def self.run(...)
      new(...).run
    end

    # personalities: optional array of trusted channels to source from. Each entry
    # identifies a channel by a `channel_id` ("UC…", used as-is) or a `handle`
    # ("@…", resolved at fetch time), as a bare string or a hash. When present,
    # videos come from those channels; otherwise the fetcher falls back to the
    # per-persona keyword queries in accounts.yml.
    def initialize(api_key: ENV.fetch('YOUTUBE_API_KEY', nil), per_channel: PER_CHANNEL,
                   personalities: nil, logger: nil)
      raise ArgumentError, 'YOUTUBE_API_KEY is required' if api_key.blank?

      @api_key = api_key
      @per_channel = per_channel
      @identifiers = normalize_identifiers(personalities)
      @logger = logger
      @channel_ids = {}
    end

    def run
      videos =
        if @identifiers.any?
          @identifiers.flat_map { |identifier| videos_for(identifier) }
        else
          queries.flat_map { |query| search({ q: query }, query) }
        end
      videos.uniq { |video| video['url'] }
    end

    private

    def normalize_identifiers(personalities)
      Array(personalities).filter_map do |entry|
        entry = entry.symbolize_keys if entry.is_a?(Hash)
        identifier = entry.is_a?(Hash) ? entry[:channel_id] || entry[:handle] : entry
        identifier.to_s.strip.presence
      end.uniq
    end

    # Pull a mix of recent + popular videos from one trusted channel.
    def videos_for(identifier)
      channel_id = resolve_channel_id(identifier)
      return [] if channel_id.blank?

      results = ORDERS.flat_map do |order|
        search({ channelId: channel_id, order: order }, "#{identifier} (#{order})")
      end
      results.uniq { |video| video['url'] }
    end

    # A "UC…" id is already a channel id (no API call); anything else is treated as
    # a handle and resolved via the channels endpoint.
    def resolve_channel_id(identifier)
      return identifier if identifier.match?(CHANNEL_ID)

      @channel_ids.fetch(identifier) do
        response = HTTParty.get(CHANNELS_URL, query: { key: @api_key, part: 'id', forHandle: identifier },
                                              open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT)
        id = response.success? ? response.parsed_response.dig('items', 0, 'id') : nil
        log("  Could not resolve #{identifier.inspect}; skipping") if id.blank?
        @channel_ids[identifier] = id
      end
    end

    def queries
      accounts = YAML.safe_load_file(DATA_DIR.join('accounts.yml'))
      accounts.filter_map { |account| account['youtube_query'].presence }.uniq
    end

    def search(params, label)
      log("Fetching videos: #{label}")
      response = HTTParty.get(SEARCH_URL, query: base_params.merge(params),
                                          open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT)
      unless response.success?
        log("  YouTube API returned #{response.code} for #{label}; skipping")
        return []
      end

      Array(response.parsed_response['items']).filter_map { |item| build_video(item) }
    end

    def base_params
      {
        key: @api_key, part: 'snippet', type: 'video', videoEmbeddable: 'true',
        safeSearch: 'strict', relevanceLanguage: 'en', maxResults: @per_channel
      }
    end

    def build_video(item)
      video_id = item.dig('id', 'videoId')
      return if video_id.blank?

      snippet = item['snippet'] || {}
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

    def log(message)
      @logger&.call(message)
    end
  end
end
