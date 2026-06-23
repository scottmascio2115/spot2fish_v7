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

  # `enabled?` also requires `configured?` (Azure Content Safety credentials).
  # Those live in Rails credentials, which decrypt locally but NOT in CI (no
  # master key), so the opted-in specs would silently skip enqueueing there.
  # Force `configured?` true for tagged specs so they exercise the feature
  # regardless of whether credentials are present in the environment.
  config.before(:each, :photo_moderation) do
    # Self-sufficient setup for tagged specs: force credentials present AND the
    # master switch on, rather than relying on the around hook's metadata branch
    # to flip the switch. (Safe for the fail-open job test, which re-stubs
    # configured? false so enabled? still computes to false.)
    allow(ContentModerationService).to receive(:configured?).and_return(true)
    Rails.configuration.x.photo_moderation_enabled = true
  end
end
