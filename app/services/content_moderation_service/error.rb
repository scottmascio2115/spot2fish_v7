# frozen_string_literal: true

class ContentModerationService
  # Raised on a non-success status or an unparseable body. ModeratePhotoJob
  # retries it, then records the photo as not screened (no verdict). Its
  # PermanentError subclass is for what a retry cannot change.
  class Error < StandardError
    # Azure's error message is kept to this many characters in logs and Sentry.
    AZURE_MESSAGE_LIMIT = 200

    # Azure's HTTP status, its `error.code` and `error.message` (control
    # characters removed, cut to AZURE_MESSAGE_LIMIT), when Azure answered.
    attr_reader :status, :azure_code, :azure_message

    def initialize(message = nil, status: nil, azure_code: nil, azure_message: nil)
      super(message)
      @status = status
      @azure_code = azure_code
      @azure_message = azure_message
    end

    class << self
      # The error for a non-success answer: 429 (rate limited) and 5xx may pass
      # later; any other 4xx will not. Built from status and Azure's error
      # body only, never from the request (which holds the image).
      def from_response(response)
        status = response.code.to_i
        code, message = azure_error_detail(response.body)
        error_class = status.between?(400, 499) && status != 429 ? PermanentError : Error
        error_class.new("Content Safety request failed: status=#{status} code=#{code} message=#{message}",
                        status:, azure_code: code, azure_message: message)
      end

      private

      # `error.code` and `error.message` from Azure's error body, or 'unknown'.
      def azure_error_detail(body)
        parsed = JSON.parse(body.to_s)
        error = parsed['error'] if parsed.is_a?(Hash)
        error = {} unless error.is_a?(Hash)
        [clean_detail(error['code']), clean_detail(error['message'])]
      rescue JSON::ParserError
        %w[unknown unknown]
      end

      # Control characters removed (no forged log lines), cut to the limit.
      def clean_detail(value)
        text = value.to_s.gsub(/[[:cntrl:]]/, '')[0, AZURE_MESSAGE_LIMIT]
        text.presence || 'unknown'
      end
    end
  end
end
