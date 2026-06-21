# frozen_string_literal: true

# Photo safety moderation (PhotoModeratable / ModeratePhotoJob) is "configured" in
# test because the Azure Content Safety credentials live in Rails credentials. Left
# on, every photo/avatar attachment in the suite would enqueue a job that makes a
# live Azure call — slow and flaky. Disable it for the whole suite by default; opt
# back in with the `:photo_moderation` tag (the moderation feature's own specs).
RSpec.configure do |config|
  config.around(:each) do |example|
    original = Rails.configuration.x.photo_moderation_enabled
    Rails.configuration.x.photo_moderation_enabled = example.metadata[:photo_moderation] ? true : false
    example.run
    Rails.configuration.x.photo_moderation_enabled = original
  end
end
