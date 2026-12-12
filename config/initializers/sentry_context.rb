# frozen_string_literal: true

# Release, request and job context on every Sentry event (lib/sentry_context.rb).
#
# Kept apart from config/initializers/sentry.rb on purpose: that file owns
# Sentry.init and the scrubbing hooks; this one only adds to what it set up,
# after every initializer has run.
Rails.application.config.after_initialize do
  SentryContext.install(Sentry.configuration) if Sentry.initialized?
end
