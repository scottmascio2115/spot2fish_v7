# frozen_string_literal: true

class ContentModerationService
  # Raised when retrying cannot help: Azure refused the request with a 4xx
  # other than 429, or the file is not an image ImageMagick can read (then no
  # request is made). ModeratePhotoJob records it once and does not retry. A
  # subclass of Error, so any other rescuer of Error still catches it.
  class PermanentError < Error; end
end
