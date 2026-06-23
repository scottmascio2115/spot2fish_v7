# frozen_string_literal: true

# The onboarding tour (Abraham/Shepherd) auto-starts on the feed for any user who
# hasn't completed it, behind a full-page modal overlay that would intercept clicks
# in unrelated specs. Disable it for system specs by default; opt back in with the
# `:onboarding` tag (see spec/system/onboarding_tour_spec.rb).
RSpec.configure do |config|
  config.around(:each, type: :system) do |example|
    original = Rails.configuration.x.onboarding_tour_enabled
    Rails.configuration.x.onboarding_tour_enabled = example.metadata[:onboarding] ? true : false
    example.run
    Rails.configuration.x.onboarding_tour_enabled = original
  end
end
