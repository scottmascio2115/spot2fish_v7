# frozen_string_literal: true

# Turns the ALLOWED_HOSTS environment variable into entries for `config.hosts`
# (Rails host authorization). Used by config/environments/production.rb, which
# loads this file directly, so it must not depend on the rest of the app.
#
#   ALLOWED_HOSTS="www.example.com, example.com, .herokuapp.com"
#
# Entries are comma-separated. An entry with a leading dot (or `*.`) allows the
# domain and all of its subdomains, as `config.hosts` does. A scheme, port,
# path or trailing dot pasted in by mistake is dropped rather than left to
# produce an entry that can never match, since a wrong entry here blocks every
# request to that hostname.
module AllowedHosts
  ENV_KEY = 'ALLOWED_HOSTS'

  # The platform health check asks for this path by IP or internal hostname, so
  # it is exempt from host checking.
  HEALTH_CHECK_PATH = '/up'

  # For `config.host_authorization = { exclude: ... }`.
  EXCLUDE = ->(request) { request.path == HEALTH_CHECK_PATH }

  module_function

  # Returns an array of host strings; empty when the variable is unset or blank.
  def parse(value)
    value.to_s.split(',').filter_map { |entry| normalize(entry) }.uniq
  end

  def from_env(env = ENV)
    parse(env[ENV_KEY])
  end

  def normalize(entry)
    host = entry.strip.downcase
    host = host.sub(%r{\A[a-z][a-z0-9+.-]*://}, '') # scheme
    host = host.sub(%r{[/?#].*\z}, '')              # path, query, fragment
    host = host.sub(/:\d+\z/, '')                   # port
    host = host.sub(/\A\*\./, '.')                  # *.example.com -> .example.com
    host = host.sub(/(?<=.)\.\z/, '')               # trailing dot
    host.match?(/[a-z0-9]/) ? host : nil
  end
end
