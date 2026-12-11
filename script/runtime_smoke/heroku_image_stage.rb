# frozen_string_literal: true

require 'json'
require 'open3'
require_relative 'harness'
require_relative 'puma_stage'

module RuntimeSmoke
  # Runs one-off commands and the `web` process of an image built by Heroku's
  # buildpacks (`pack build --builder heroku/builder:24`, see
  # .github/workflows/heroku-build.yml). Containers share the host's network,
  # so the database, Redis and storage emulator are reached on localhost just as
  # the other stages reach them.
  class HerokuImage
    # Every variable the containers are given. Nothing else crosses from the
    # runner into the image: RAILS_ENV and friends must come from the image.
    PASSED_ENV = %w[
      DATABASE_URL REDIS_URL SECRET_KEY_BASE
      AZURE_STORAGE_ACCOUNT_NAME AZURE_STORAGE_ACCESS_KEY AZURE_STORAGE_BLOB_HOST SKIP_STORAGE_VERIFY
    ].freeze
    # Outgoing mail would go to the production SMTP host. Pin it to loopback so
    # a stray delivery is refused locally instead of leaving the runner.
    BLOCKED_HOSTS = %w[smtp.gmail.com].freeze

    attr_reader :name

    def initialize(name)
      @name = name
    end

    # The process types the buildpacks recorded from the Procfile:
    # { "web" => "bundle exec puma ...", "release" => "..." }.
    def process_types
      metadata = JSON.parse(label('io.buildpacks.build.metadata'))
      metadata.fetch('processes').to_h do |process|
        [process.fetch('type'), (Array(process['command']) + Array(process['args'])).join(' ')]
      end
    end

    def default_process
      JSON.parse(label('io.buildpacks.build.metadata'))['buildpack-default-process-type']
    end

    def label(key)
      out, status = Open3.capture2('docker', 'image', 'inspect', '--format', "{{ index .Config.Labels \"#{key}\" }}",
                                   name)
      RuntimeSmoke.fail!("docker image inspect #{name} failed") unless status.success?
      out.strip
    end

    # A one-off container, the image's equivalent of a one-off dyno: the
    # launcher sets up the buildpacks' environment, then runs the command.
    # Returns [combined output, success?].
    def run(*command, env: {})
      out, status = Open3.capture2e(*docker_run(env), '--rm', '--entrypoint', 'launcher', name, '--', *command)
      [out, status.success?]
    end

    # Runs a Procfile process type to completion (the release phase).
    def run_process(type, env: {})
      out, status = Open3.capture2e(*docker_run(env), '--rm', '--entrypoint', type, name)
      [out, status.success?]
    end

    def docker_run(env)
      args = %w[docker run --network host]
      BLOCKED_HOSTS.each { |host| args.push('--add-host', "#{host}:127.0.0.1") }
      PASSED_ENV.each { |key| args.push('--env', key) if ENV[key] }
      env.each { |key, value| args.push('--env', "#{key}=#{value}") }
      args
    end
  end

  # The image's default process (`web`) in a container, with the interface the
  # Puma stage's checks use.
  class ContainerServer < Server
    # The memory of the smallest dynos (512 MB, with swap allowed beyond it as
    # on the platform). The buildpacks size WEB_CONCURRENCY from this limit, so
    # it also makes the process count the one such a dyno gets.
    DYNO_LIMITS = %w[--memory 512m --memory-swap 1g].freeze

    def initialize(image:, container: "spot2fish-web-#{Process.pid}")
      super(name: 'heroku-image-web')
      @image = image
      @container = container
    end

    def start
      # No command and no entrypoint: what runs is the image's default process
      # type. PORT is the only thing the platform adds.
      system(*@image.docker_run('PORT' => port.to_s), *DYNO_LIMITS, '--detach', '--name', @container, @image.name,
             out: File::NULL, exception: true)
      booted = RuntimeSmoke.wait_until(BOOT_TIMEOUT, interval: 0.5) { exited? || up? }
      RuntimeSmoke.fail!("the web process did not come up within #{BOOT_TIMEOUT}s:\n#{log}") unless booted && !exited?
      self
    end

    def exited?
      inspect_state('{{ .State.Running }}') != 'true'
    end

    def exit_code
      inspect_state('{{ .State.ExitCode }}').to_i
    end

    def oom_killed?
      inspect_state('{{ .State.OOMKilled }}') == 'true'
    end

    def log
      out, = Open3.capture2e('docker', 'logs', @container)
      File.write(log_path, out)
      out
    end

    # `docker stop` sends SIGTERM to the container's main process and SIGKILL
    # once the grace period is over, which is what the platform does to a dyno.
    # Returns the seconds the stop took.
    def stop(grace:)
      started = RuntimeSmoke.monotonic
      system('docker', 'stop', '--time', grace.to_s, @container, out: File::NULL, exception: true)
      RuntimeSmoke.monotonic - started
    end

    def kill
      log
      system('docker', 'rm', '--force', @container, out: File::NULL, err: File::NULL)
    end

    # What the image's launch environment sets WEB_CONCURRENCY to inside this
    # container (the Node.js buildpack derives it from the memory limit).
    def web_concurrency
      out, = Open3.capture2e('docker', 'exec', @container, 'launcher', '--', 'printenv', 'WEB_CONCURRENCY')
      out.strip
    end

    # The memory the container's processes hold, in megabytes.
    def memory_mb
      out, = Open3.capture2('docker', 'stats', '--no-stream', '--format', '{{ .MemUsage }}', @container)
      amount, unit = out.strip.split(' / ').first.to_s.match(/([\d.]+)\s*(\w+)/)&.captures
      return nil unless amount

      amount.to_f * { 'KiB' => 1.0 / 1024, 'MiB' => 1, 'GiB' => 1024 }.fetch(unit, 0)
    end

    private

    def inspect_state(format)
      out, = Open3.capture2e('docker', 'inspect', '--format', format, @container)
      out.strip
    end
  end

  # A browser's worth of state for one signed-in visitor: cookies and the CSRF
  # token of the last page.
  class Visitor
    attr_reader :last

    def initialize(server)
      @server = server
      @cookies = {}
    end

    def get(path)
      remember(@server.get(path, headers: headers))
    end

    def post(path, form)
      body = URI.encode_www_form({ 'authenticity_token' => csrf_token }.merge(form))
      remember(@server.post(path, body: body, headers: headers))
    end

    def csrf_token
      @last.body[/name="csrf-token" content="([^"]+)"/, 1] ||
        @last.body[/name="authenticity_token" value="([^"]+)"/, 1]
    end

    private

    def headers
      { 'Cookie' => @cookies.map { |key, value| "#{key}=#{value}" }.join('; '), 'Accept' => 'text/html' }
    end

    def remember(response)
      response.get_fields('set-cookie').to_a.each do |cookie|
        key, value = cookie.split(';').first.split('=', 2)
        @cookies[key] = value
      end
      @last = response
    end
  end

  # Runs the image Heroku's buildpacks built the way the platform runs a
  # release: provision, the `release` process, then the `web` process bound to
  # $PORT, and checks over HTTP what a person would check after a deploy.
  #
  #   HEROKU_IMAGE           the image to run (required)
  #   HEROKU_IMAGE_POSTGRES  name or id of the Postgres container, for psql
  #   plus the variables in HerokuImage::PASSED_ENV
  module HerokuImageStage
    extend RuntimeSmoke

    # The platform sends SIGKILL 30 seconds after SIGTERM.
    TERM_GRACE = 30
    SMOKE_EMAIL = 'heroku-build-smoke@example.test'
    # A link the unfurl job refuses to fetch (loopback), so the job runs to the
    # end without leaving the machine.
    SMOKE_LINK = 'http://localhost/heroku-build-smoke'
    # The web container runs with a 512 MB dyno's memory. Single-mode Puma with
    # the queue inside it holds about 160 MB after these checks; a second copy
    # of the app (cluster mode with one worker) took it to about 245 MB.
    MEMORY_LIMIT_MB = 300

    module_function

    def run
      image = HerokuImage.new(ENV.fetch('HEROKU_IMAGE'))
      step('The image carries the Procfile') { procfile(image) }
      step('Provision: empty database, storage container, a confirmed account') { provision(image) }
      step('Release phase: the image\'s `release` process') { release(image) }
      step('Web: the image\'s default process, bound to $PORT') { web(image) }
    end

    def procfile(image)
      declared = File.readlines(File.join(ROOT, 'Procfile'), chomp: true).grep(/\A\w+:/).to_h do |line|
        line.split(/:\s*/, 2)
      end
      built = image.process_types
      check("declares web and release (#{declared.keys.join(', ')})") { (%w[web release] - declared.keys).empty? }
      declared.each do |type, command|
        check("process type `#{type}` runs the Procfile's command: #{command}") { built[type].to_s.include?(command) }
      end
      check('the default process is `web`') { image.default_process == 'web' }
      out, ok = image.run('bash', '-c', 'echo "RAILS_ENV=$RAILS_ENV BUNDLE_WITHOUT=$BUNDLE_WITHOUT"; ' \
                                        'ruby -v; node -v; bundle list | grep -cE "rspec-core|capybara" || true')
      puts out.gsub(/^/, '       ')
      check('the image sets RAILS_ENV=production itself') { ok && out.include?('RAILS_ENV=production') }
      check("the image runs the Ruby in .ruby-version (#{ruby_version})") { out.include?("ruby #{ruby_version}") }
      check('development and test gems are not in the image') do
        out.include?('BUNDLE_WITHOUT=development:test') && out.lines.last.strip == '0'
      end
    end

    def ruby_version
      File.read(File.join(ROOT, '.ruby-version')).strip
    end

    def provision(image)
      out, ok = image.run('bin/rails', 'db:create', 'db:schema:load')
      check("db:create db:schema:load in the image#{":\n#{out}" unless ok}") { ok }
      out, ok = image.run('bin/rails', 'runner', <<~RUBY)
        client = ActiveStorage::Blob.service.client
        abort "refusing: not the emulator" unless client.generate_uri("probe").to_s.start_with?(ENV.fetch("AZURE_STORAGE_BLOB_HOST"))
        client.create_container unless client.container_exist?
        user = User.new(email: "#{SMOKE_EMAIL}", password: "#{smoke_password}", agreed_to_terms: true,
                        birthdate: Date.new(1990, 1, 1))
        user.skip_confirmation!
        user.save!
        puts "provisioned user \#{user.id}"
      RUBY
      check("storage container and account created by a one-off process#{":\n#{out}" unless ok}") do
        ok && out.include?('provisioned user')
      end
    end

    def smoke_password
      @smoke_password ||= SecureRandom.hex(16)
    end

    def release(image)
      out, ok = image.run_process('release')
      puts out.gsub(/^/, '       ')
      check('the release process exits 0') { ok }
      check('storage:verify did a real round trip against the storage service') do
        out.include?('storage:verify: upload, download and signed URL round trip OK')
      end
      check('db:migrate left no pending migration') do
        _, pending_ok = image.run('bin/rails', 'db:abort_if_pending_migrations')
        pending_ok
      end
      out, ok = image.run_process('release', env: { 'AZURE_STORAGE_ACCESS_KEY' => ['wrong key'].pack('m0') })
      check('the release process fails when the storage key is wrong') do
        !ok && out.include?('storage:verify FAILED')
      end
    end

    def web(image)
      server = ContainerServer.new(image: image).start
      puts "       (the buildpacks set WEB_CONCURRENCY=#{server.web_concurrency.inspect} in a 512 MB container)"
      PumaStage.boot_banner(server, 0, 3)
      PumaStage.health_check(server)
      PumaStage.assets(server, PumaStage.landing_page(server))
      pages(server)
      PumaStage.sign_in_round_trip(server)
      PumaStage.keep_alive(server)
      PumaStage.concurrent_requests(server)
      PumaStage.websocket(server)
      visitor = sign_in(server)
      job_from_a_request(server, visitor)
      memory(server)
      clean_stop(server)
      PumaStage.quiet_log(server)
    ensure
      server&.kill
    end

    # The pages a signed-out visitor and a crawler land on, each with every
    # fingerprinted asset it references.
    def pages(server)
      { 'sign-in page' => '/users/sign_in', 'sign-up page' => '/users/sign_up',
        'public spots index' => '/fishing-spots', 'public spots map' => '/fishing-spots/map' }.each do |label, path|
        page = server.get(path)
        check("#{label} (#{path}) renders") { page.code == '200' && page.body.include?('</html>') }
        PumaStage.assets(server, page)
      end
    end

    def sign_in(server)
      check('the feed is closed to a signed-out visitor') { %w[302 303].include?(server.get('/feed').code) }
      visitor = Visitor.new(server)
      visitor.get('/users/sign_in')
      response = visitor.post('/users/sign_in', 'user[email]' => SMOKE_EMAIL, 'user[password]' => smoke_password)
      check("signing in with the provisioned account is accepted (#{response.code} -> #{response['location']})") do
        %w[302 303].include?(response.code) && !response['location'].to_s.include?('auth=login')
      end
      account = visitor.get('/users/edit')
      check('the session is that account (its settings page shows its email)') do
        account.code == '200' && account.body.include?(SMOKE_EMAIL)
      end
      feed = visitor.get('/feed')
      check('the signed-in feed renders with the post composer') do
        feed.code == '200' && feed.body.include?('</html>') && feed.body.include?('action="/posts"')
      end
      PumaStage.assets(server, feed)
      visitor
    end

    # A post with a web link enqueues UnfurlLinkJob from the controller. Only
    # the web container is running, so the only thing that can execute it is
    # the Solid Queue supervisor inside that Puma.
    def job_from_a_request(server, visitor)
      check('before the request no job has ever been stored') { sql('select count(*) from solid_queue_jobs') == '0' }
      response = visitor.post('/posts', 'post[body]' => 'Heroku build smoke', 'post[link_url]' => SMOKE_LINK)
      check("POST /posts is accepted (#{response.code})") { %w[302 303].include?(response.code) }
      check('the request stored an UnfurlLinkJob in Solid Queue') do
        sql("select count(*) from solid_queue_jobs where class_name = 'UnfurlLinkJob'") == '1'
      end
      check('the supervisor inside the web process executed it') do
        wait_until(60, interval: 0.5) { sql('select count(*) from solid_queue_jobs where finished_at is null') == '0' }
      end
      check('no job failed') { sql('select count(*) from solid_queue_failed_executions') == '0' }
      check('exactly one supervisor is registered, with a worker, dispatcher and scheduler') do
        sql("select string_agg(kind, ',' order by kind) from solid_queue_processes") ==
          'Dispatcher,Scheduler,Supervisor(async),Worker'
      end
      check('the job was performed in the web container') { server.log.include?('Performed UnfurlLinkJob') }
    end

    def memory(server)
      megabytes = server.memory_mb
      check('the container reports its memory use') { megabytes }
      puts "       (web container holds #{megabytes.round} MB of its 512 MB after the checks)"
      check("it holds less than #{MEMORY_LIMIT_MB} MB after a light smoke run") { megabytes < MEMORY_LIMIT_MB }
    end

    def clean_stop(server)
      seconds = server.stop(grace: TERM_GRACE)
      puts "       (stopped in #{seconds.round(1)}s, exit code #{server.exit_code})"
      check("SIGTERM stops the container inside the #{TERM_GRACE}s grace period") { seconds < TERM_GRACE - 2 }
      check('it exited by itself (0 or 143), not by SIGKILL') do
        [0, 143].include?(server.exit_code) && !server.oom_killed?
      end
      log = server.log
      check('shutdown was graceful') { log.include?('Gracefully') }
      check('the Solid Queue supervisor shut down with Puma') do
        log.scan('Started Supervisor(async)').size == 1 && log.scan('Shutdown Supervisor(async)').size == 1
      end
      check('no queue process is left registered') { sql('select count(*) from solid_queue_processes') == '0' }
    end

    def sql(query)
      database = URI(ENV.fetch('DATABASE_URL')).path.delete_prefix('/')
      out, status = Open3.capture2e('docker', 'exec', ENV.fetch('HEROKU_IMAGE_POSTGRES'), 'psql', '-U', 'postgres',
                                    '-d', database, '-X', '-A', '-t', '-q', '-v', 'ON_ERROR_STOP=1', '-c', query)
      fail!("psql failed: #{out}") unless status.success?
      out.strip
    end
  end

  # Photo handling with the stack image's own ImageMagick and codecs: runs
  # script/heroku_image/image_processing_check.rb in a one-off container.
  module HerokuImagePhotosStage
    extend RuntimeSmoke

    module_function

    def run
      image = HerokuImage.new(ENV.fetch('HEROKU_IMAGE'))
      step('Photos: JPEG, PNG and HEIC through the upload path, inside the image') do
        out, ok = image.run('bundle', 'exec', 'rails', 'runner', 'script/heroku_image/image_processing_check.rb')
        puts out.gsub(/^/, '       ')
        check('the image processing check passes in the image') do
          ok && out.include?('Image processing on the stack image passed')
        end
      end
    end
  end
end
