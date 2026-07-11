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
    include VideoResults

    SEARCH_URL = 'https://www.googleapis.com/youtube/v3/search'
    CHANNELS_URL = 'https://www.googleapis.com/youtube/v3/channels'
    PLAYLIST_ITEMS_URL = 'https://www.googleapis.com/youtube/v3/playlistItems'
    CHANNEL_ID = /\AUC[A-Za-z0-9_-]{22}\z/ # a YouTube channel id, usable directly
    DATA_DIR = Rails.root.join('db/data/starter_feed')
    PER_CHANNEL = 3
    ORDERS = %w[date viewCount].freeze # "mix": recent uploads + greatest hits
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 5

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

    # Newest uploads from each trusted channel, via its uploads playlist —
    # ~1 quota unit per channel versus ~100 per search call, which is what
    # makes a nightly production fetch affordable (search across the full
    # channel list would blow the default 10k/day quota).
    def recent_uploads
      videos = @identifiers.flat_map { |identifier| uploads_for(identifier) }
      videos.uniq { |video| video['url'] }
    end

    private

    def uploads_for(identifier)
      channel_id = resolve_channel_id(identifier)
      return [] if channel_id.blank?

      log("Fetching uploads: #{identifier}")
      # A channel's uploads playlist id is its channel id with UC → UU; no
      # extra API call needed to derive it. playlistItems nests the video id
      # under snippet.resourceId (unlike search, where it's at id.videoId).
      params = { key: @api_key, part: 'snippet', playlistId: channel_id.sub(/\AUC/, 'UU'),
                 maxResults: @per_channel }
      fetch_items(PLAYLIST_ITEMS_URL, params, identifier).filter_map do |item|
        snippet = item['snippet'] || {}
        build_video(snippet, snippet.dig('resourceId', 'videoId'))
      end
    end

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
      fetch_items(SEARCH_URL, base_params.merge(params), label).filter_map do |item|
        build_video(item['snippet'] || {}, item.dig('id', 'videoId'))
      end
    end

    def fetch_items(url, params, label)
      response = HTTParty.get(url, query: params, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT)
      unless response.success?
        log("  YouTube API returned #{response.code} for #{label}; skipping")
        return []
      end

      Array(response.parsed_response['items'])
    end

    def base_params
      {
        key: @api_key, part: 'snippet', type: 'video', videoEmbeddable: 'true',
        safeSearch: 'strict', relevanceLanguage: 'en', maxResults: @per_channel
      }
    end

    def log(message)
      @logger&.call(message)
    end
  end
end
