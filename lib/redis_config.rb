# frozen_string_literal: true

require 'openssl'

# Connection settings for the production Redis, shared by the cache store
# (config/environments/production.rb) and checked against config/cable.yml in
# the specs. Loaded directly by the environment file, so it must not depend on
# the rest of the app.
module RedisConfig
  ENV_KEY = 'REDIS_URL'
  DEFAULT_URL = 'redis://localhost:6379/1'

  module_function

  def url(env = ENV)
    env.fetch(ENV_KEY, DEFAULT_URL)
  end

  def tls?(url)
    url.to_s.start_with?('rediss://')
  end

  # The hosted Redis serves TLS (rediss://) with a self-signed certificate
  # chain, so peer verification is skipped; with it on, every connection fails
  # and the cache (and the Rack::Attack counters riding on it) silently stops
  # working. Empty for a plain redis:// URL.
  def ssl_params(url)
    tls?(url) ? { verify_mode: OpenSSL::SSL::VERIFY_NONE } : {}
  end

  # Options for `config.cache_store = :redis_cache_store, ...`.
  #
  # The store swallows Redis errors and behaves like an empty cache, which also
  # switches the Rack::Attack throttles off. The error handler reports that to
  # Sentry (rate-limited) instead of only logging it; see
  # lib/cache_error_reporter.rb. That constant is resolved when an error
  # happens, long after boot.
  def cache_options(url = self.url)
    options = { url: url }
    options[:ssl_params] = ssl_params(url) if tls?(url)
    options[:error_handler] = lambda do |method:, returning:, exception:|
      CacheErrorReporter.call(method: method, returning: returning, exception: exception)
    end
    options
  end
end
