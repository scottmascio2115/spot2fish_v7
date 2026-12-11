# frozen_string_literal: true

require 'json'
require 'open3'
require_relative 'harness'

module RuntimeSmoke
  # Redis as the running app uses it, in cluster mode behind Puma: throttle
  # counters shared between workers, an Action Cable broadcast published by a
  # second process and delivered over a WebSocket, and then a Redis outage in
  # the middle of the run: the site must keep answering 200 while Redis is
  # gone and pick everything up again when it is back.
  #
  # The outage is produced by the commands in RUNTIME_SMOKE_REDIS_STOP and
  # RUNTIME_SMOKE_REDIS_START (the workflow stops and starts the service
  # container).
  module RedisStage
    extend RuntimeSmoke

    LOGIN_LIMIT = 10 # throttle('logins/ip') in config/initializers/rack_attack.rb
    STREAM = 'runtime_smoke'
    # How many sockets stay subscribed through the outage. With two workers,
    # this many connections all landing on one of them is a 1-in-128 event, so
    # in practice both workers' pub/sub listeners are put through the outage.
    HELD_SUBSCRIBERS = 8
    OUTAGE_SECONDS = 6
    # Prints the loaded client versions and the signed stream name a browser
    # would subscribe with, then broadcasts every line it reads on stdin the
    # way UnfurlLinkJob broadcasts a card.
    BROADCASTER = <<~RUBY.freeze
      $stdout.sync = true
      puts "redis \#{Redis::VERSION} redis-client \#{RedisClient::VERSION}"
      puts Turbo::StreamsChannel.signed_stream_name("#{STREAM}")
      while (line = $stdin.gets)
        begin
          Turbo::StreamsChannel.broadcast_update_to("#{STREAM}", target: "runtime_smoke", html: line.strip)
          puts "sent"
        rescue Redis::BaseError => e
          puts "failed \#{e.class}"
        end
      end
    RUBY

    module_function

    def run
      step('Redis behind Puma (cluster mode, WEB_CONCURRENCY=2)') do
        server = Server.new(name: 'redis', env: { 'WEB_CONCURRENCY' => '2' })
        begin
          server.start
          throttle_counts_and_blocks(server)
          with_broadcaster do |broadcaster|
            cable_round_trip(server, broadcaster)
            outage(server, broadcaster)
          end
          check('SIGTERM still stops Puma cleanly') { server.terminate(timeout: 30) }
        ensure
          server.kill
        end
      end
    end

    # A second app process (think: another dyno, or a job) that publishes
    # Action Cable broadcasts on request. Yields an object with the signed
    # stream name and a `broadcast(payload)` that reports whether the publish
    # went out.
    def with_broadcaster
      Open3.popen2({ 'RAILS_ENV' => 'production' }, 'bundle', 'exec', 'rails', 'runner', BROADCASTER,
                   chdir: ROOT) do |stdin, stdout, wait|
        versions = stdout.gets.to_s.strip
        check("the app runs the locked client (#{versions})") do
          versions == "redis #{locked_version('redis')} redis-client #{locked_version('redis-client')}"
        end
        signed_name = stdout.gets.to_s.strip
        check('a second process boots and signs the stream name') { !signed_name.empty? }
        broadcast = lambda do |payload|
          stdin.puts(payload)
          stdout.gets.to_s.strip == 'sent'
        end
        yield Struct.new(:signed_name, :broadcast).new(signed_name, broadcast)
        stdin.close
        check('the broadcasting process exits cleanly') { wait.value.success? }
      end
    end

    # A fresh documentation-range address per call, sent the way the router
    # sends the client address, so counters from other checks never interfere.
    def client_ip
      "203.0.113.#{@next_ip = (@next_ip || rand(1..150)) + 1}"
    end

    def login_attempt(server, ip)
      body = URI.encode_www_form('user[email]' => "nobody-#{SecureRandom.hex(4)}@example.test",
                                 'user[password]' => 'not-the-password')
      server.post('/users/sign_in', body: body, headers: { 'X-Forwarded-For' => ip })
    end

    def throttle_counts_and_blocks(server)
      ip = client_ip
      codes = Array.new(LOGIN_LIMIT) { login_attempt(server, ip).code }
      check("the first #{LOGIN_LIMIT} sign-in posts from one address are not throttled (#{codes.tally})") do
        codes.none?('429') && codes.all? { |code| code.to_i < 500 }
      end
      blocked = login_attempt(server, ip)
      check("post #{LOGIN_LIMIT + 1} is answered 429: the count is exact across both workers") do
        blocked.code == '429' && blocked.body.include?('Skipper needs a breather')
      end
      check('another address is still let through') { login_attempt(server, client_ip).code != '429' }
    end

    def cable_round_trip(server, broadcaster)
      socket = subscribe(server, broadcaster.signed_name)
      check('GET /cable upgraded to a WebSocket and Action Cable confirmed the subscription') { socket }
      payload = "smoke-#{SecureRandom.hex(8)}"
      check('the second process publishes a broadcast') { broadcaster.broadcast.call(payload) }
      check('the broadcast arrives on the WebSocket through Redis pub/sub') do
        socket.wait_for(15) { |text| text.include?(payload) }
      end
    ensure
      socket&.close
    end

    # Returns the subscribed socket, or nil when the upgrade or the
    # subscription confirmation (sent once Redis acknowledged SUBSCRIBE) did
    # not happen.
    def subscribe(server, signed_name)
      socket = WebSocket.new(port: server.port)
      identifier = JSON.generate(channel: 'Turbo::StreamsChannel', signed_stream_name: signed_name)
      socket.send_text(JSON.generate(command: 'subscribe', identifier: identifier))
      return socket if socket.upgraded? && socket.wait_for(15) { |text| text.include?('confirm_subscription') }

      socket.close
      nil
    end

    def outage(server, broadcaster)
      stop, start = %w[RUNTIME_SMOKE_REDIS_STOP RUNTIME_SMOKE_REDIS_START].map do |name|
        ENV.fetch(name) { fail!("#{name} is not set") }
      end
      held = Array.new(HELD_SUBSCRIBERS) { subscribe(server, broadcaster.signed_name) }
      check("#{HELD_SUBSCRIBERS} browsers are subscribed before the outage") { held.all? }
      stopped_at = monotonic
      begin
        check('Redis is stopped mid-run') { system(stop, out: File::NULL) && wait_until(30) { !redis_listening? } }
        serves_without_redis(server)
        # Long enough that one immediate retry cannot paper over it.
        sleep 0.2 while monotonic - stopped_at < OUTAGE_SECONDS
      ensure
        system(start, out: File::NULL)
      end
      check('Redis is started again') { wait_until(60) { redis_listening? } }
      puts "       (Redis was away for #{(monotonic - stopped_at).round(1)}s)"
      recovers(server, broadcaster, held)
    ensure
      Array(held).compact.each(&:close)
    end

    def recovers(server, broadcaster, held)
      check('throttling counts again without a restart') do
        wait_until(30, interval: 1) do
          ip = client_ip
          Array.new(LOGIN_LIMIT + 1) { login_attempt(server, ip).code }.last == '429'
        end
      end
      # Every worker's listener has to resubscribe by itself. Broadcast until
      # each browser that was connected before the outage has heard one.
      payload = "recovered-#{SecureRandom.hex(8)}"
      waiting = held.dup
      check("all #{held.size} browsers connected before the outage receive broadcasts again") do
        wait_until(90, interval: 1) do
          broadcaster.broadcast.call(payload)
          waiting.reject! { |socket| socket.wait_for(1) { |text| text.include?(payload) } }
          waiting.empty?
        end
      end
      cable_round_trip(server, broadcaster)
    end

    def serves_without_redis(server)
      %w[/ /users/sign_in /users/sign_up /up].each do |path|
        check("GET #{path} is 200 with Redis down") { server.get(path).code == '200' }
      end
      ip = client_ip
      codes = Array.new(LOGIN_LIMIT + 2) { login_attempt(server, ip).code }
      check("sign-in posts are still handled, throttles failing open (#{codes.tally})") do
        codes.none?('429') && codes.all? { |code| code.to_i < 500 }
      end
      check('the failure is logged by the cache error reporter') do
        wait_until(5) { server.log.include?('[cache] Redis cache') }
      end
      socket = WebSocket.new(port: server.port)
      check('new WebSocket connections are still welcomed') do
        socket.upgraded? && socket.wait_for(10) { |text| text.include?('"welcome"') }
      end
      socket.close
      check('Puma and its workers are still running') { !server.exited? && server.up? }
    end

    def redis_listening?
      uri = URI(ENV.fetch('REDIS_URL', 'redis://localhost:6379/1'))
      Socket.tcp(uri.host, uri.port, connect_timeout: 1) do |socket|
        socket.write("PING\r\n")
        socket.wait_readable(1) && socket.readpartial(16).start_with?('+PONG')
      end
    rescue SystemCallError, IOError
      false
    end
  end
end
