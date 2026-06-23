# frozen_string_literal: true

Rails.application.configure do
  # Master switch for automated photo safety moderation (see PhotoModeratable /
  # ModeratePhotoJob). On everywhere by default; the test suite flips it off so the
  # full RSpec run never enqueues jobs that would make live Azure Content Safety
  # calls (spec/support/photo_moderation.rb opts specific specs back in via the
  # `:photo_moderation` tag). Credentials live in Rails credentials, so without
  # this gate "configured?" would be true in test too.
  config.x.photo_moderation_enabled = true
end
