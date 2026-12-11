# frozen_string_literal: true

# The git commit this process was built from, for the post-deploy gate
# (bin/post-deploy-check): after a deploy it asks GET /up/revision and compares
# the answer with the commit that was just released, so an old release that is
# still answering cannot pass for the new one.
#
# Sources, first match wins:
#   1. HEROKU_BUILD_COMMIT / HEROKU_SLUG_COMMIT: set by the platform on every
#      dyno when the "dyno metadata" feature is on.
#   2. A REVISION file at the app root: written at build time by
#      `rake revision:write` (hooked onto assets:precompile) from SOURCE_VERSION,
#      which the platform's build sets for git-push builds.
#   3. "unknown".
#
# Only something that looks like a commit sha is ever returned, so a stray
# value in one of those variables is never echoed to the public endpoint.
module AppRevision
  UNKNOWN = 'unknown'
  ENV_KEYS = %w[HEROKU_BUILD_COMMIT HEROKU_SLUG_COMMIT].freeze
  FILE = 'REVISION'
  SHA = /\A[0-9a-f]{7,40}\z/

  module_function

  def current(env: ENV, root: Rails.root)
    candidates = ENV_KEYS.map { |key| env[key] } << read_file(root)
    candidates.filter_map { |value| normalize(value) }.first || UNKNOWN
  end

  def normalize(value)
    sha = value.to_s.strip.downcase
    sha if sha.match?(SHA)
  end

  def read_file(root)
    path = Pathname(root).join(FILE)
    path.file? ? path.read(64) : nil
  rescue SystemCallError
    nil
  end
end
