# frozen_string_literal: true

require 'httparty'
require 'base64'

# Screens uploaded images for offensive content via Azure AI Content Safety's
# image:analyze API. This is a safety net only — it checks for sexual, violent,
# hateful and self-harm imagery, not whether a photo is "fishing related".
#
# Like TurnstileVerifier, this fails open: when no endpoint/key is configured
# (development, test, CI without keys) `configured?` is false and callers skip
# moderation so local flows and specs aren't blocked. Enforcement only kicks in
# once content_safety_url + content_safety_api_key are set.
#
# See docs/azure_cost_controls.md for the Azure resource + spend guidance.
class ContentModerationService
  include HTTParty

  # Raised on a non-success status or an unparseable body. The moderation job
  # rescues this and fails open (logs to Sentry, leaves the upload untouched).
  class Error < StandardError; end

  # Keep this short: image moderation runs in a background job, but a slow Azure
  # response still shouldn't pin a worker.
  REQUEST_TIMEOUT = 20

  API_VERSION = '2024-09-01'

  # Azure Content Safety severities are 0/2/4/6. Default to flagging 4 ("medium")
  # and above so the everyday lake/boat/grip-and-grin shot sails through while
  # genuinely offensive imagery is caught. Tunable without a deploy.
  DEFAULT_THRESHOLD = 4

  # Result of one image analysis. `safe?` is the verdict; `flagged` lists the
  # { category:, severity: } pairs that met or exceeded the threshold.
  Result = Struct.new(:flagged, keyword_init: true) do
    def safe?
      flagged.empty?
    end

    # Compact human-readable summary for a Report reason, e.g. "Sexual (6), Violence (4)".
    def summary
      flagged.map { |c| "#{c[:category]} (#{c[:severity]})" }.join(', ')
    end
  end

  def self.configured?
    endpoint.present? && api_key.present?
  end

  # Whether moderation should actually run: credentials present AND the master
  # switch on (off in the test suite — see config/initializers/content_moderation.rb).
  def self.enabled?
    configured? && Rails.application.config.x.photo_moderation_enabled
  end

  def self.endpoint
    ENV.fetch('content_safety_url', nil) || Rails.application.credentials[:content_safety_url]
  end

  def self.api_key
    ENV.fetch('content_safety_api_key', nil) || Rails.application.credentials[:content_safety_api_key]
  end

  def self.threshold
    (ENV.fetch('content_safety_threshold', nil) || DEFAULT_THRESHOLD).to_i
  end

  # `image_bytes` is the raw (binary) image data, e.g. `attachment.download`.
  def analyze_image(image_bytes)
    body = { image: { content: Base64.strict_encode64(image_bytes) } }.to_json
    response = self.class.post(analyze_url, request_options(body))
    parse(response)
  end

  private

  def analyze_url
    base = self.class.endpoint.to_s.chomp('/')
    "#{base}/contentsafety/image:analyze?api-version=#{API_VERSION}"
  end

  def request_options(body)
    {
      headers: {
        'Content-Type' => 'application/json',
        'Ocp-Apim-Subscription-Key' => self.class.api_key
      },
      body:,
      timeout: REQUEST_TIMEOUT
    }
  end

  def parse(response)
    raise Error, "Content Safety request failed (#{response.code})" unless response.success?

    categories = JSON.parse(response.body)['categoriesAnalysis']
    raise Error, 'Content Safety returned an unexpected response' unless categories.is_a?(Array)

    Result.new(flagged: flagged_categories(categories))
  rescue JSON::ParserError => e
    raise Error, "Content Safety returned an unparseable response: #{e.message}"
  end

  def flagged_categories(categories)
    categories.filter_map do |c|
      severity = c['severity'].to_i
      next if severity < self.class.threshold

      { category: c['category'], severity: }
    end
  end
end
