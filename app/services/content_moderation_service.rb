# frozen_string_literal: true

require 'httparty'
require 'base64'
require 'tmpdir'

# Screens uploaded images for offensive content via Azure AI Content Safety's
# image:analyze API. This is a safety net only — it checks for sexual, violent,
# hateful and self-harm imagery, not whether a photo is "fishing related".
#
# When no endpoint/key is configured (development, test, CI without keys)
# `configured?` is false and callers skip moderation so local flows and specs
# aren't blocked. Enforcement only kicks in once content_safety_url +
# content_safety_api_key are set.
#
# Every image is transcoded to a small, metadata-free JPEG before it is sent
# (#transcode). Failures are raised, never turned into a verdict: Error for
# what may pass on a retry (429, 5xx, a malformed answer), PermanentError for
# what cannot (any other 4xx, a file ImageMagick cannot read). Both carry
# Azure's status, error code and message, never the image (error.rb,
# permanent_error.rb).
#
# See docs/azure_cost_controls.md for the Azure resource + spend guidance.
class ContentModerationService
  include HTTParty

  # Raised by ImageMagick (through ImageProcessing) for a file it cannot read.
  UNREADABLE_IMAGE_ERRORS = [MiniMagick::Error, MiniMagick::Invalid, ImageProcessing::Error].freeze

  # Keep this short: image moderation runs in a background job, but a slow Azure
  # response still shouldn't pin a worker.
  REQUEST_TIMEOUT = 20

  API_VERSION = '2024-09-01'

  # Every image is sent as a JPEG no larger than this on its longer side, so an
  # original that is too big or in a format Azure does not read (HEIC/HEIF) is
  # still screened. Small enough to stay far under Azure's per-image size limit.
  MAX_DIMENSION = 2048
  JPEG_QUALITY = 85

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
  # It is transcoded first (see #transcode); the original bytes are never sent.
  def analyze_image(image_bytes)
    body = { image: { content: Base64.strict_encode64(transcode(image_bytes)) } }.to_json
    response = self.class.post(analyze_url, request_options(body))
    parse(response)
  end

  private

  # First frame only (GIF, multi-image HEIC), shrunk to fit MAX_DIMENSION (never
  # enlarged), as a JPEG with every bit of metadata stripped, so no EXIF/GPS
  # leaves the app. One path for every image: no format sniffing. Works on temp
  # files only; nothing is written to Active Storage.
  def transcode(image_bytes)
    Dir.mktmpdir('moderation') do |dir|
      source = File.join(dir, 'original')
      File.binwrite(source, image_bytes)
      destination = File.join(dir, 'screened.jpg')
      jpeg_pipeline(source).call(destination:)
      File.binread(destination)
    end
  rescue *UNREADABLE_IMAGE_ERRORS => e
    raise PermanentError.new("Content Safety not called: image could not be read (#{e.class.name})",
                             azure_code: 'unreadable_image', azure_message: e.class.name)
  end

  def jpeg_pipeline(source)
    ImageProcessing::MiniMagick
      .source(source)
      .loader(page: 0)
      .resize_to_limit(MAX_DIMENSION, MAX_DIMENSION)
      .convert('jpg')
      .saver(quality: JPEG_QUALITY, strip: true)
  end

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
    raise Error.from_response(response) unless response.success?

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
