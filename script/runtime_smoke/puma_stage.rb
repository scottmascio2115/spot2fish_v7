# frozen_string_literal: true

require_relative 'harness'

module RuntimeSmoke
  # Boots the real config/puma.rb in production mode, in single mode and in
  # cluster mode, and checks what used to be confirmed by hand after a deploy:
  # the server binds and reports the expected version and thread counts, pages
  # and assets are served, concurrent and keep-alive requests work, request
  # bodies arrive, the Action Cable socket upgrades, a hot restart comes back,
  # SIGTERM stops it cleanly inside the platform's grace period, and nothing in
  # the config draws a warning.
  module PumaStage
    extend RuntimeSmoke

    # The platform gives a process 30 seconds after SIGTERM before SIGKILL.
    TERM_GRACE = 30
    # Anything Puma says about the config that is not plain startup output.
    # Rails does not report deprecations in production, so a match is Puma's.
    CONFIG_WARNING = /deprecat|will be removed|is not supported|warning|unknown|invalid/i
    ASSET_REFERENCE = %r{(?:href|src)="(/assets/[^"]+)"}

    module_function

    def run
      # Defaults: no WEB_CONCURRENCY, no RAILS_MAX_THREADS, no PIDFILE.
      step('Puma, single mode with the config defaults') do
        exercise(Server.new(name: 'puma-single', env: { 'RAILS_MAX_THREADS' => nil, 'PIDFILE' => nil }),
                 workers: 0, threads: 3)
      end
      # Every variable config/puma.rb reads, set the way a platform sets them
      # (as strings).
      step('Puma, cluster mode (WEB_CONCURRENCY=2, RAILS_MAX_THREADS=5, PIDFILE)') do
        pidfile = File.join(LOG_DIR, 'puma-cluster.pid')
        FileUtils.rm_f(pidfile)
        env = { 'WEB_CONCURRENCY' => '2', 'RAILS_MAX_THREADS' => '5', 'PIDFILE' => pidfile }
        exercise(Server.new(name: 'puma-cluster', env: env), workers: 2, threads: 5, pidfile: pidfile)
      end
    end

    def exercise(server, workers:, threads:, pidfile: nil)
      server.start
      boot_banner(server, workers, threads)
      check('PIDFILE holds the server pid') { File.read(pidfile).to_i == server.pid } if pidfile
      serves_traffic(server)
      hot_restart(server, workers)
      serves_traffic(server)
      clean_stop(server, workers)
      check('PIDFILE is removed on shutdown') { !File.exist?(pidfile) } if pidfile
      quiet_log(server)
    ensure
      server.kill
    end

    def boot_banner(server, workers, threads)
      log = server.log
      version = locked_version('puma')
      check("runs the locked Puma #{version}") { log.include?("Puma version: #{version}") }
      check("thread pool is #{threads}..#{threads}") do
        log.match?(/Min threads: #{threads}\b/) && log.match?(/Max threads: #{threads}\b/)
      end
      check('environment is production') { log.include?('Environment: production') }
      check("listens on IPv4 0.0.0.0:#{server.port}") { log.include?("Listening on http://0.0.0.0:#{server.port}") }
      # config/puma.rb loads Solid Queue's Puma plugin in production; it hooks
      # the launcher's boot, restart and stop events.
      check('the Solid Queue supervisor and its worker start inside Puma') do
        wait_until(30) { server.log.include?('Started Supervisor(async)') && server.log.include?('Started Worker') }
      end
      if workers.zero?
        check('single mode') { log.include?('Puma starting in single mode') }
      else
        check("cluster mode with #{workers} workers") do
          log.include?('Puma starting in cluster mode') && log.match?(/Workers: #{workers}\b/)
        end
        check('every worker booted') { wait_until(60) { booted_workers(server).size >= workers } }
      end
    end

    def booted_workers(server)
      server.log.scan(/Worker \d+ \(PID: (\d+)\) booted/).flatten.map(&:to_i)
    end

    def serves_traffic(server)
      health_check(server)
      page = landing_page(server)
      assets(server, page)
      sign_in_round_trip(server)
      keep_alive(server)
      concurrent_requests(server)
      websocket(server)
    end

    def health_check(server)
      check('GET /up is 200 without X-Forwarded-Proto (the health check is exempt from the SSL redirect)') do
        server.get('/up', forwarded_proto: nil).code == '200'
      end
    end

    def landing_page(server)
      plain = server.get('/', forwarded_proto: nil)
      check('plain-HTTP GET / is redirected to https') do
        plain.code == '301' && plain['location'].to_s.start_with?('https://')
      end
      page = server.get('/')
      check('signed-out landing page renders (200, HTML, HSTS)') do
        page.code == '200' && page['content-type'].to_s.include?('text/html') &&
          page.body.include?('</html>') && page['strict-transport-security']
      end
      check('responses carry a Date header') { page['date'] }
      page
    end

    def assets(server, page)
      paths = page.body.scan(ASSET_REFERENCE).flatten.uniq
      check('landing page references the precompiled CSS and JS bundles') do
        %w[css js].all? { |ext| paths.any? { |p| p.match?(%r{/application-\h+\.#{ext}\z}) } }
      end
      paths.each do |path|
        response = server.get(path)
        check("asset #{File.basename(path).sub(/-\h{20,}/, '')} is served with a far-future cache header") do
          response.code == '200' && response.body.bytesize.positive? &&
            response['cache-control'].to_s.match?(/max-age=\d{8}/)
        end
      end
    end

    # A real form post through the whole stack: CSRF token and session cookie
    # from the rendered page, a body large enough that Puma spools it to disk,
    # a database lookup, and Devise's "invalid credentials" re-render.
    def sign_in_round_trip(server)
      form = server.get('/users/sign_in')
      token = form.body[/name="authenticity_token" value="([^"]+)"/, 1]
      cookie = form.get_fields('set-cookie').to_a.map { |c| c.split(';').first }.join('; ')
      check('sign-in page renders with a CSRF token and a session cookie') do
        form.code == '200' && token && !cookie.empty?
      end
      body = URI.encode_www_form('authenticity_token' => token,
                                 'user[email]' => "nobody-#{SecureRandom.hex(4)}@example.test",
                                 'user[password]' => 'not-the-password', 'padding' => 'x' * 300_000)
      response = server.post('/users/sign_in', body: body, headers: { 'Cookie' => cookie, 'Accept' => 'text/html' })
      # Devise's failure app answers bad credentials with a redirect back to
      # the form (or a 422 re-render, depending on its route); never a 5xx.
      check("POST /users/sign_in with a 300 KB body reaches Devise and is refused (got #{response.code})") do
        %w[302 303 422].include?(response.code)
      end
      check('the refused sign-in was looked up in the database by the worker that served it') do
        # The request's JSON log line (lib/structured_log.rb): a 401 that spent
        # time in the database.
        wait_until(5) { server.log.match?(/"event":"request".*"status":401.*"db_ms":(?!0\.0[,}])[\d.]+/) }
      end
    end

    def keep_alive(server)
      codes = server.http.start do |connection|
        Array.new(5) do
          request = Net::HTTP::Get.new('/up')
          response = connection.request(request)
          [response.code, response['connection'].to_s.downcase]
        end
      end
      check('five requests are served over one keep-alive connection') do
        codes.all? { |code, connection| code == '200' && connection != 'close' }
      end
    end

    def concurrent_requests(server)
      paths = ['/', '/users/sign_in', '/up', '/users/sign_up']
      codes = Array.new(12) do |i|
        Thread.new { Array.new(5) { |j| server.get(paths[(i + j) % paths.size]).code } }
      end.flat_map(&:value)
      check("#{codes.size} requests from 12 concurrent clients all return 200") { codes.all?('200') }
    end

    def websocket(server)
      socket = WebSocket.new(port: server.port)
      check('GET /cable upgrades to a WebSocket (101)') { socket.upgraded? }
      check('Action Cable sends its welcome frame') { socket.wait_for(10) { |text| text.include?('"welcome"') } }
    ensure
      socket&.close
    end

    # SIGUSR2 re-executes Puma in place (what `pumactl restart` and
    # `bin/rails restart` via the tmp_restart plugin do).
    def hot_restart(server, workers)
      boots_before = server.log.scan('Puma starting in').size
      workers_before = booted_workers(server)
      server.signal('USR2')
      check('hot restart (SIGUSR2) comes back and serves again') do
        wait_until(Server::BOOT_TIMEOUT, interval: 0.5) do
          server.log.scan('Puma starting in').size > boots_before && !server.exited? && server.up?
        end
      end
      return if workers.zero?

      check('hot restart booted a fresh set of workers') do
        wait_until(60) { (booted_workers(server) - workers_before).size >= workers }
      end
    end

    def clean_stop(server, workers)
      worker_pids = booted_workers(server).last(workers)
      seconds = server.terminate(timeout: TERM_GRACE)
      check("SIGTERM stops Puma inside the #{TERM_GRACE}s grace period") { seconds }
      puts "       (stopped in #{seconds.round(1)}s)"
      status = server.status
      check('exit is a clean SIGTERM exit (status 0, 143, or terminated by TERM)') do
        status.success? || status.exitstatus == 143 || status.termsig == Signal.list['TERM']
      end
      check('shutdown was graceful') { server.log.include?('Gracefully') }
      # Since the last boot only: on a hot restart the plugin itself starts a
      # supervisor just before Puma re-executes, and that one never logs a stop.
      last_boot = server.log.split('Puma starting in').last
      check('the Solid Queue supervisor shut down with Puma') do
        last_boot.scan('Started Supervisor(async)').size == 1 &&
          last_boot.scan('Shutdown Supervisor(async)').size == 1
      end
      check('no worker process is left behind') do
        wait_until(5) { worker_pids.none? { |pid| alive?(pid) } }
      end
    end

    def alive?(pid)
      Process.kill(0, pid)
      true
    rescue Errno::ESRCH
      false
    end

    def quiet_log(server)
      log = server.log
      warnings = puma_lines(log).grep(CONFIG_WARNING)
      check("Puma printed no deprecation or config warning#{": #{warnings.inspect}" if warnings.any?}") do
        warnings.empty?
      end
      errors = log.lines.grep(/\b(FATAL|ERROR)\b|Error \(|Exception/)
      check("no error was logged while serving#{": #{errors.first(5).inspect}" if errors.any?}") { errors.empty? }
    end

    # Rails writes every log line as a JSON object (or, with LOG_FORMAT=plain,
    # tagged with the request id); what is left is Puma's own output.
    def puma_lines(log)
      log.lines.grep_v(/\A(\[\h{8}-\h{4}-|\{"time":)/)
    end
  end
end
