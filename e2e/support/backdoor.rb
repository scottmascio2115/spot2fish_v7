# frozen_string_literal: true

# Test-data door for the Playwright journey suite (e2e/journeys.spec.ts), run as
#
#   bin/rails runner e2e/support/backdoor.rb
#
# against the throwaway database of the CI `e2e` job. It serves the commands
# in e2e/support/backdoor/commands.rb over HTTP on 127.0.0.1.
#
# It exists for the things a journey cannot or should not do through the
# browser: give each journey its own anglers (every journey is independent of
# the others and of test order), plant state that would take minutes or cost
# money to reach by clicking (usage rows up to the Skipper cap, eight failed
# sign-ins), stand in for the one outbound fetch that has no local form (a link
# preview), and read back facts no page shows (that nothing was queued for a
# trip invite). Everything a user sees is asserted in the browser, not here.
e2e_boot = Rails.env.test? && ENV['E2E_REAL_BACKENDS'] == '1'
abort 'e2e/support/backdoor.rb only runs for the E2E journey boot.' unless e2e_boot

require_relative 'backdoor/commands'
require_relative 'backdoor/anglers'
require_relative 'backdoor/showcase'
require_relative 'backdoor/bite_history'
require_relative 'backdoor/recent_catch'
require_relative 'backdoor/old_shared_catch'
require_relative 'backdoor/trophy_catch'
require_relative 'backdoor/shared_catch'
require_relative 'backdoor/trip'

# One long-lived process answers every journey (booting Rails per call would
# cost seconds each): Playwright starts it as a `webServer`, and journey.ts
# POSTs `/<command>` with a JSON body to 127.0.0.1 only.
module E2eBackdoor
  module Server
    module_function

    def run(port)
      require 'socket'
      server = TCPServer.new('127.0.0.1', port)
      puts "[backdoor] listening on 127.0.0.1:#{port}"
      $stdout.flush
      loop { serve(server.accept) }
    end

    def serve(client)
      request_line = client.gets.to_s
      status, payload = answer(request_line, client.read(content_length(client)))
      json = payload.to_json
      client.write("HTTP/1.1 #{status} OK\r\nContent-Type: application/json\r\n" \
                   "Content-Length: #{json.bytesize}\r\nConnection: close\r\n\r\n#{json}")
    ensure
      client.close
    end

    def content_length(client)
      length = 0
      while (line = client.gets) && line != "\r\n"
        length = line.split(':', 2).last.to_i if line.downcase.start_with?('content-length:')
      end
      length
    end

    def answer(request_line, body)
      return [200, { ok: true }] if request_line.start_with?('GET /health')

      command = request_line.split[1].to_s.delete_prefix('/')
      return [404, { error: "Unknown backdoor command: #{command}" }] unless COMMANDS.include?(command)

      # `rails runner` wraps this whole script in one executor run, so the query
      # cache would answer every later read from the first one.
      [200, ActiveRecord::Base.uncached { E2eBackdoor.public_send(command, JSON.parse(body.presence || '{}')) }]
    rescue StandardError => e
      [500, { error: "#{e.class}: #{e.message}" }]
    end
  end
end

E2eBackdoor::Server.run(ENV.fetch('E2E_BACKDOOR_PORT', 4011).to_i)
