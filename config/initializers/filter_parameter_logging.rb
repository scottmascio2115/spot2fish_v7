# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += %i[
  passw email secret token _key crypt salt certificate otp ssn cvv cvc
]

# Location and Skipper prompts are private too: a spot's exact coordinates are
# the thing the app promises to keep secret, the discover/feed "near me"
# requests carry the angler's own position, and prompts are free text.
#
# These are anchored regexes, not symbols. A symbol matches anywhere in the
# key, so :lat would also hide `platform` and :long would hide
# `long_description`; an anchored regex only matches the whole key, at any
# nesting depth (`spot[lat]` is filtered, `catch[length]` is not).
#
# `q` is deliberately left alone: it is a name search on three of the four
# routes that use it and a typed town name on the fourth.
Rails.application.config.filter_parameters += [
  /\A(lat|lng|long|latitude|longitude)\z/,
  /\Aprompt\z/,
  # Active Storage's signed file ids travel in the path and work as bearer
  # tokens for the file; StructuredLog replaces them in the logged path.
  /\Asigned_(blob_)?id\z/,
  # The UUID a phone gives a catch: it outlives a deleted catch by 8 days
  # (DeletedCatchUuid), and every resend and undo carries it.
  /\Aclient_uuid\z/,
  # A catch's time zone (S2F-230) hints at where the angler is.
  /\Acaught_at_zone\z/
]
