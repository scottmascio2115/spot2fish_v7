# frozen_string_literal: true

module LoadTest
  # Whether a DATABASE_URL may be emptied: a database called *load_test* on this
  # machine, and nothing that could quietly send the connection somewhere else.
  module LocalDatabase
    # No ?options: they can name another host or database.
    URL = %r{\Apostgres(?:ql)?://(?:[^@/?]*@)?(?:localhost|127\.0\.0\.1)?(?::\d+)?/\w*load_test\w*\z}
    # What libpq reads when the address leaves the host out.
    REDIRECTS = %w[PGHOST PGHOSTADDR PGSERVICE].freeze
    LOCAL = %r{\A(?:localhost|127\.0\.0\.1|/.*)?\z}

    def self.allowed?(url, env = ENV)
      URL.match?(url.to_s) && REDIRECTS.all? { |name| LOCAL.match?(env[name].to_s) }
    end
  end
end
