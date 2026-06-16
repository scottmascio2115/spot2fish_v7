# frozen_string_literal: true

module StarterFeed
  # Fetches real, embeddable fishing videos from the YouTube Data API v3 using the
  # per-persona search queries in accounts.yml, and returns rows shaped for
  # db/data/starter_feed/videos.yml. The result is cached to that file by the
  # `starter_feed:fetch_videos` rake task so the backfill never needs a live key.
  #
  # Ensuring results are actually fishing-related (search relevance alone is not
  # enough — keyword matches surface cooking/music/vlog noise) is layered:
  #   1. an optional channel allowlist (most reliable: only known fishing channels);
  #   2. a keyword relevance filter on each result's own title/description;
  #   3. safeSearch=strict + English relevance on the query itself.
  # The committed videos.yml is the final human-review gate before anything ships.
  #
  # We link to the canonical watch URL — Spot2Fish embeds YouTube's own player
  # (attribution back to source), it does not rehost the video.
  class YoutubeFetcher
    SEARCH_URL = 'https://www.googleapis.com/youtube/v3/search'
    DATA_DIR = Rails.root.join('db/data/starter_feed')
    PER_QUERY = 3
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 5

    # A result is kept only if its title/description actually reads like fishing.
    FISHING_TERMS = /
      \b(
        fish(ing|erman|ermen)? | angl(er|ing) | catch | tackle | bait | lure | reel | rod |
        cast(ing)? | trout | bass | redfish | snook | tarpon | salmon | steelhead | walleye |
        crappie | catfish | flounder | halibut | inshore | offshore | surfcast | jig |
        fly[\s-]?fishing | saltwater | freshwater | kayak\sfish
      )\b
    /ix

    def self.run(...)
      new(...).run
    end

    # channel_ids: optional allowlist of YouTube channel IDs (UC…). When present,
    # only videos from those channels are kept.
    def initialize(api_key: ENV.fetch('YOUTUBE_API_KEY', nil), per_query: PER_QUERY,
                   channel_ids: nil, logger: nil)
      raise ArgumentError, 'YOUTUBE_API_KEY is required' if api_key.blank?

      @api_key = api_key
      @per_query = per_query
      @channel_ids = Array(channel_ids).presence
      @logger = logger
    end

    def run
      queries.flat_map { |query| search(query) }.uniq { |video| video['url'] }
    end

    private

    def queries
      accounts = YAML.safe_load_file(DATA_DIR.join('accounts.yml'))
      accounts.filter_map { |account| account['youtube_query'].presence }.uniq
    end

    def search(query)
      log("Fetching videos for: #{query}")
      response = HTTParty.get(SEARCH_URL, query: search_params(query),
                                          open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT)
      unless response.success?
        log("  YouTube API returned #{response.code} for #{query.inspect}; skipping")
        return []
      end

      Array(response.parsed_response['items']).filter_map { |item| build_video(item) }
    end

    def search_params(query)
      {
        key: @api_key, q: query, part: 'snippet', type: 'video',
        videoEmbeddable: 'true', safeSearch: 'strict', relevanceLanguage: 'en',
        maxResults: @per_query
      }
    end

    def build_video(item)
      video_id = item.dig('id', 'videoId')
      return if video_id.blank?

      snippet = item['snippet'] || {}
      return unless allowed_channel?(snippet) && fishing_related?(snippet)

      {
        'url' => "https://www.youtube.com/watch?v=#{video_id}",
        'title' => snippet['title'],
        'channel' => snippet['channelTitle'],
        'link_image_url' => snippet.dig('thumbnails', 'high', 'url')
      }.compact
    end

    def allowed_channel?(snippet)
      return true if @channel_ids.nil?

      @channel_ids.include?(snippet['channelId'])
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
