# frozen_string_literal: true

require 'json'
require 'open3'
require 'stringio'
require 'zlib'
require_relative 'harness'

module RuntimeSmoke
  # Sentry end to end in production mode: the real initializer, the real HTTP
  # transport and background worker, Puma in cluster mode. The DSN points at a
  # listener inside this script, so nothing leaves the machine; what arrives
  # there is exactly what Sentry would have been sent.
  #
  # The failing request is the app's own admin-only /admin/sentry_test, reached by
  # creating an admin in the throwaway database and signing in over HTTP.
  module SentryStage
    extend RuntimeSmoke

    # check_in: the OperationsCheck recurring task's cron monitor check-in, sent
    # every 10 minutes by the Puma-hosted Solid Queue supervisor; it can land
    # while this stage listens. The leak check below still scans it.
    ALLOWED_ITEM_TYPES = %w[event transaction sessions client_report check_in].freeze
    LATITUDE = '27.951234'
    LONGITUDE = '-82.456789'
    FORWARDED_IP = '203.0.113.201'
    CONFIG_DUMP = <<~RUBY
      config = Sentry.configuration
      puts JSON.generate(
        sdk: Sentry::VERSION, rails_sdk: Sentry::Rails::VERSION, environment: config.environment,
        dsn_host: config.dsn&.host, traces_sample_rate: config.traces_sample_rate, sample_rate: config.sample_rate,
        profiles_sample_rate: config.profiles_sample_rate, send_default_pii: config.send_default_pii,
        ignored_statuses: config.trace_ignore_status_codes, structured_logging: config.rails.structured_logging.enabled,
        sending_allowed: config.sending_allowed?
      )
    RUBY
    CREATE_ADMIN = <<~RUBY
      email, password = $stdin.gets.strip, $stdin.gets.strip
      User.create!(email: email, password: password, password_confirmation: password, admin: true,
                   agreed_to_terms: true, email_enrolled: false, birthdate: Date.new(1990, 1, 1),
                   confirmed_at: Time.current)
      puts "created"
    RUBY

    # Collects the envelopes the SDK posts to its DSN.
    class Listener
      attr_reader :port

      def initialize
        @server = TCPServer.new('127.0.0.1', 0)
        @port = @server.addr[1]
        @items = []
        @lock = Mutex.new
        @thread = Thread.new { loop { Thread.new(@server.accept) { |socket| serve(socket) } } }
      end

      # [{ type:, payload: }, ...] for every envelope item received so far.
      def items
        @lock.synchronize { @items.dup }
      end

      def stop
        @thread.kill
        @server.close
      end

      private

      def serve(socket)
        while (request_line = socket.gets)
          headers = {}
          while (line = socket.gets) && !line.strip.empty?
            name, value = line.split(':', 2)
            headers[name.downcase] = value.strip
          end
          body = socket.read(headers['content-length'].to_i)
          record(body, headers) if request_line.start_with?('POST') && request_line.include?('/envelope')
          socket.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\n\r\n{}")
        end
      rescue IOError, SystemCallError
        nil
      ensure
        socket.close
      end

      def record(body, headers)
        body = Zlib::GzipReader.new(StringIO.new(body)).read if headers['content-encoding'] == 'gzip'
        lines = body.split("\n").drop(1) # envelope header
        parsed = lines.each_slice(2).filter_map do |item_header, payload|
          { type: JSON.parse(item_header)['type'], payload: JSON.parse(payload) } if payload
        end
        @lock.synchronize { @items.concat(parsed) }
      end
    end

    module_function

    def run
      step('Sentry: the initializer in production mode') { effective_configuration }
      step('Sentry: a failing request behind Puma reaches the DSN') do
        listener = Listener.new
        server = Server.new(name: 'sentry', env: {
                              'WEB_CONCURRENCY' => '2', 'SENTRY_TRACES_SAMPLE_RATE' => '1.0',
                              'SENTRY_DSN' => "http://smokekey@127.0.0.1:#{listener.port}/42"
                            })
        begin
          server.start
          failing_request(server, listener)
          check('SIGTERM still stops Puma cleanly') { server.terminate(timeout: 30) }
          check('no SDK error or warning was logged') { server.log.lines.grep(/\[sentry\].*(error|warn|fail)/i).empty? }
        ensure
          server.kill
          listener.stop
        end
      end
    end

    def runner(script, env: {}, stdin: '')
      environment = { 'RAILS_ENV' => 'production', 'SENTRY_TRACES_SAMPLE_RATE' => nil, 'SENTRY_DSN' => nil }.merge(env)
      output, status = Open3.capture2(environment, 'bundle', 'exec', 'rails', 'runner', script,
                                      chdir: ROOT, stdin_data: stdin)
      fail!("rails runner failed:\n#{output}") unless status.success?
      output
    end

    def effective_configuration
      dsn = { 'SENTRY_DSN' => 'http://smokekey@127.0.0.1:9/42' }
      config = JSON.parse(runner(CONFIG_DUMP, env: dsn).lines.last)
      check("the app runs the locked SDK (sentry-ruby #{config['sdk']}, sentry-rails #{config['rails_sdk']})") do
        config['sdk'] == locked_version('sentry-ruby') && config['rails_sdk'] == locked_version('sentry-rails')
      end
      check('with a DSN set, sending is allowed in the production environment') do
        config['environment'] == 'production' && config['dsn_host'] == '127.0.0.1' && config['sending_allowed']
      end
      check('traces are sampled at 0.1 by default, errors at 1.0, profiling is off') do
        config.values_at('traces_sample_rate', 'sample_rate', 'profiles_sample_rate').map(&:to_s) == ['0.1', '1.0', '']
      end
      check('send_default_pii is off, structured logging is off, every status is traced') do
        config['send_default_pii'] == false && config['structured_logging'] == false && config['ignored_statuses'] == []
      end
      override = JSON.parse(runner(CONFIG_DUMP, env: dsn.merge('SENTRY_TRACES_SAMPLE_RATE' => '0.25')).lines.last)
      check('SENTRY_TRACES_SAMPLE_RATE overrides the trace sample rate') do
        override['traces_sample_rate'].to_s == '0.25'
      end
      without_dsn = JSON.parse(runner(CONFIG_DUMP).lines.last)
      check('without SENTRY_DSN the app boots and sends nothing') { without_dsn['sending_allowed'] == false }
    end

    def failing_request(server, listener)
      email = "smoke-admin-#{SecureRandom.hex(6)}@example.test"
      password = SecureRandom.hex(16)
      check('an admin exists in the throwaway database') do
        runner(CREATE_ADMIN, stdin: "#{email}\n#{password}\n").include?('created')
      end

      anonymous = server.get('/admin/sentry_test')
      check('/admin/sentry_test is not reachable signed out') { %w[302 303 404].include?(anonymous.code) }

      cookie = sign_in(server, email, password)
      response = server.get("/admin/sentry_test?lat=#{LATITUDE}&lng=#{LONGITUDE}", headers: {
                              'Cookie' => cookie, 'X-Forwarded-For' => FORWARDED_IP,
                              'Referer' => "https://example.test/discover?lat=#{LATITUDE}&lng=#{LONGITUDE}"
                            })
      check('the signed-in admin gets a 500 from /admin/sentry_test') { response.code == '500' }

      events = wait_until(30) { error_events(listener).then { |found| found unless found.empty? } }
      check('an error envelope arrives at the DSN') { events }
      sleep 3 # anything sent twice would have arrived by now
      events = error_events(listener)
      check('the exception was reported exactly once') { events.size == 1 }
      inspect_event(events.first, listener, [email, password, cookie.split('=', 2).last, LATITUDE, LONGITUDE,
                                             FORWARDED_IP])
    end

    def sign_in(server, email, password)
      form = server.get('/users/sign_in')
      token = form.body[/name="authenticity_token" value="([^"]+)"/, 1]
      body = URI.encode_www_form('authenticity_token' => token, 'user[email]' => email, 'user[password]' => password)
      response = server.post('/users/sign_in', body: body,
                                               headers: { 'Cookie' => cookies(form), 'Accept' => 'text/html' })
      check('the admin signs in over HTTP') do
        %w[302 303].include?(response.code) && !response['location'].to_s.include?('auth=login')
      end
      cookies(response)
    end

    def cookies(response)
      response.get_fields('set-cookie').to_a.map { |cookie| cookie.split(';').first }.join('; ')
    end

    def error_events(listener)
      listener.items.select { |item| item[:type] == 'event' }.map { |item| item[:payload] }
    end

    def inspect_event(event, listener, secrets)
      exception = event.dig('exception', 'values').to_a.last.to_h
      check('it is the RuntimeError raised by Admin::SentryTestsController#show') do
        exception['type'] == 'RuntimeError' && exception['value'].to_s.include?('This is a test error for Sentry.') &&
          event['transaction'] == 'Admin::SentryTestsController#show'
      end
      check('it is marked production, unhandled, with a stack trace and a request id tag') do
        event['environment'] == 'production' && exception.dig('mechanism', 'handled') == false &&
          exception.dig('stacktrace', 'frames').to_a.any? && event['tags'].to_h.keys == ['request_id']
      end
      check("it was sent by sentry-ruby #{locked_version('sentry-ruby')}") do
        event.dig('sdk', 'version') == locked_version('sentry-ruby')
      end
      request = event['request'].to_h
      check('the request URL has no query string, there is no body, and Cookie is masked') do
        !request['url'].to_s.include?('?') && !request.key?('data') && !request.key?('query_string') &&
          request.dig('headers', 'Cookie') == '[Filtered]' && request['cookies'].to_h.empty?
      end
      check('there is no Referer header and no user is attached') do
        !request['headers'].to_h.key?('Referer') && event['user'].to_h.empty?
      end

      transactions = wait_until(20) do
        found = listener.items.select { |item| item[:type] == 'transaction' }
        found if found.any? { |item| item[:payload]['transaction'] == 'Admin::SentryTestsController#show' }
      end
      check('with the sample rate at 1.0, transactions arrive too, the failing request among them') { transactions }

      everything = JSON.generate(listener.items)
      File.write(File.join(LOG_DIR, 'sentry-envelopes.json'), JSON.pretty_generate(listener.items))
      leaked = secrets.select { |secret| everything.include?(secret) }
      check('no envelope contains the email, password, session cookie, coordinates or client IP') { leaked.empty? }
      types = listener.items.map { |item| item[:type] }.uniq
      sent = types.sort.join(', ')
      check("only events, transactions, sessions, client reports and cron check-ins were sent (#{sent})") do
        (types - ALLOWED_ITEM_TYPES).empty?
      end
    end
  end
end
