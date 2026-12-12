# frozen_string_literal: true

# Production writes JSON log lines (lib/structured_log.rb). The logger and the
# request-start line are set up in config/environments/production.rb; this
# swaps Rails' prose "Processing by / Parameters / Completed" lines for the one
# JSON request line once the framework's own subscribers are attached.
Rails.application.config.after_initialize do
  StructuredLog.install! if Rails.application.config.x.structured_log == true
end
