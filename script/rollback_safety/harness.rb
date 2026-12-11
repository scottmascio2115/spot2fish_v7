# frozen_string_literal: true

# Plumbing for script/rollback_safety.rb: start a release's web process, and
# talk to it the way a browser does (cookies, CSRF tokens, form posts).
#
# Standard library only and run with plain `ruby`, because it drives two
# releases that each have their own Ruby and their own bundle: nothing here may
# depend on either.

require 'fileutils'
require 'net/http'
require 'securerandom'
require 'socket'
require 'uri'

module RollbackSafety
  ROOT = File.expand_path('../..', __dir__)
  LOG_DIR = File.join(ROOT, 'tmp', 'rollback_safety')

  class Failure < StandardError; end

  module_function

  def check(description)
    result = yield
    raise Failure, description unless result

    puts "  ok   #{description}"
    result
  end

  def step(title)
    puts "\n== #{title}"
    yield
  end

  def wait_until(seconds, interval: 0.5)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      result = yield
      return result if result
      return nil if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep interval
    end
  end

  def free_port
    server = TCPServer.new('127.0.0.1', 0)
    server.addr[1]
  ensure
    server&.close
  end

  # Empties the Redis database the two releases share as their cache, so a
  # cache check starts from entries only one of them wrote. Speaks the inline
  # form of the Redis protocol; no client gem.
  def flush_cache(redis_url)
    uri = URI(redis_url)
    socket = TCPSocket.new(uri.host, uri.port || 6379)
    database = uri.path.to_s.delete_prefix('/')
    unless database.empty?
      socket.write("SELECT #{database}\r\n")
      socket.gets
    end
    socket.write("FLUSHDB\r\n")
    reply = socket.gets.to_s
    raise Failure, "could not flush the shared cache: #{reply.strip}" unless reply.start_with?('+OK')
  ensure
    socket&.close
  end

  # One release of the app: a checkout, and the Ruby that runs it.
  class Release
    # Variables the parent's own Ruby and Bundler set. A release must resolve
    # its own, from its own directory.
    INHERITED = /\A(BUNDLE_|RUBYOPT\z|RUBYLIB\z|GEM_HOME\z|GEM_PATH\z|RBENV_VERSION\z)/

    attr_reader :name, :dir

    def initialize(name:, dir:, ruby_bin:)
      @name = name
      @dir = File.expand_path(dir)
      @ruby_bin = File.expand_path(ruby_bin)
      raise Failure, "#{name}: no checkout at #{@dir}" unless File.exist?(File.join(@dir, 'config', 'puma.rb'))
      raise Failure, "#{name}: no ruby in #{@ruby_bin}" unless File.executable?(File.join(@ruby_bin, 'ruby'))
    end

    # The environment a child process of this release gets: the parent's,
    # without its Ruby/Bundler settings, with this release's Ruby first on PATH.
    def env(extra = {})
      base = ENV.to_h.reject { |key, _| key.match?(INHERITED) }
      base.merge('PATH' => "#{@ruby_bin}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH')}",
                 'BUNDLE_WITHOUT' => 'development:test').merge(extra)
    end

    def version
      File.read(File.join(@dir, 'Gemfile.lock'))[/^    rails \((.+)\)$/, 1]
    end
  end

  # A release's `web` process, started with the command both Procfiles use:
  # `bundle exec puma -C config/puma.rb`, production environment, PORT set.
  class Server
    BOOT_TIMEOUT = 180
    # Exceptions that mean "this code and this schema disagree". A request that
    # hits one is already a 5xx; this also catches them in background work,
    # which has no response to inspect.
    SCHEMA_ERROR = /ActiveRecord::(StatementInvalid|NotNullViolation|RecordNotUnique|InvalidForeignKey|
                    UnknownAttributeError|SubclassNotFound|ConnectionNotEstablished)|
                    ActiveModel::(MissingAttributeError|UnknownAttributeError)|PG::[A-Z]\w+/x

    attr_reader :release, :port, :log_path

    def initialize(release, env, log_name: release.name)
      FileUtils.mkdir_p(LOG_DIR)
      @release = release
      @port = RollbackSafety.free_port
      @log_path = File.join(LOG_DIR, "#{log_name}.log")
      File.write(@log_path, '')
      @env = release.env(env.merge('RAILS_ENV' => 'production', 'PORT' => @port.to_s))
    end

    def start
      File.open(@log_path, 'a') do |log_file|
        @pid = Process.spawn(@env, 'bundle', 'exec', 'puma', '-C', 'config/puma.rb',
                             chdir: @release.dir, out: log_file, err: log_file,
                             pgroup: true, unsetenv_others: true)
      end
      # /users/sign_in exists in every release (the old one has no /up) and
      # renders a full page: layout, assets, session, database.
      booted = RollbackSafety.wait_until(BOOT_TIMEOUT) { exited? || answers? }
      raise Failure, "#{@release.name}: Puma did not come up:\n#{log.lines.last(40).join}" unless booted && !exited?

      self
    end

    def answers?
      Browser.new(self).get('/users/sign_in').code == '200'
    rescue SystemCallError, Net::ReadTimeout, Net::OpenTimeout, EOFError
      false
    end

    def exited?
      return true if @status

      _, @status = Process.wait2(@pid, Process::WNOHANG)
      !@status.nil?
    end

    def log
      File.read(@log_path)
    end

    def schema_errors
      log.lines.grep(SCHEMA_ERROR).map(&:strip).uniq
    end

    def stop
      return if @pid.nil? || exited?

      Process.kill('TERM', @pid)
      return if RollbackSafety.wait_until(30, interval: 0.2) { exited? }

      Process.kill('KILL', -Process.getpgid(@pid))
      Process.wait(@pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end
  end

  # A signed-in (or not) visitor: keeps cookies, sends the CSRF token, and
  # treats any 5xx as a failure. Requests look like the ones the platform
  # router forwards: plain HTTP with X-Forwarded-Proto: https.
  class Browser
    attr_accessor :cookies, :server

    def initialize(server, cookies: {})
      @server = server
      @cookies = cookies.dup
    end

    # The same visitor arriving at the other release: same cookies, as happens
    # to every browser when the code under it is swapped.
    def on(server)
      self.class.new(server, cookies: @cookies)
    end

    def get(path, headers: {})
      perform(Net::HTTP::Get.new(path), headers)
    end

    # Loads `from` to pick up a CSRF token, then submits the form. Pass
    # `token:` to submit a token obtained elsewhere instead.
    def post(path, params = {}, from: '/users/sign_in', method: nil, token: nil)
      token ||= csrf_token(from)
      request = Net::HTTP::Post.new(path)
      fields = params.merge('authenticity_token' => token)
      fields['_method'] = method if method
      request.body = URI.encode_www_form(flatten(fields))
      request['Content-Type'] = 'application/x-www-form-urlencoded'
      perform(request, {})
    end

    def delete(path, params = {}, from: '/users/sign_in')
      post(path, params, from: from, method: 'delete')
    end

    # GET that follows redirects (a form post's redirect, flash included).
    def visit(path, limit: 5)
      response = get(path)
      while response.is_a?(Net::HTTPRedirection) && limit.positive?
        response = get(URI(response['location']).request_uri)
        limit -= 1
      end
      response
    end

    def follow(response)
      response.is_a?(Net::HTTPRedirection) ? visit(URI(response['location']).request_uri) : response
    end

    def csrf_token(path)
      body = visit(path).body.to_s
      body[/<meta name="csrf-token" content="([^"]+)"/, 1] ||
        raise(Failure, "#{@server.release.name}: no CSRF token on #{path}")
    end

    private

    def perform(request, headers)
      request['X-Forwarded-Proto'] = 'https'
      request['Accept'] = 'text/html,application/xhtml+xml'
      request['Cookie'] = @cookies.map { |name, value| "#{name}=#{value}" }.join('; ') unless @cookies.empty?
      headers.each { |name, value| request[name] = value }
      response = Net::HTTP.start('127.0.0.1', @server.port, open_timeout: 5, read_timeout: 60) do |http|
        http.request(request)
      end
      remember_cookies(response)
      if response.code.to_i >= 500
        raise Failure, "#{@server.release.name}: #{request.method} #{request.path} answered #{response.code}"
      end

      response
    end

    def remember_cookies(response)
      Array(response.get_fields('set-cookie')).each do |line|
        name, value = line.split(';', 2).first.split('=', 2)
        expired = line.match?(/max-age=0\b/i) || line.match?(/expires=Thu, 01 Jan 1970/i)
        expired || value.to_s.empty? ? @cookies.delete(name) : @cookies[name] = value
      end
    end

    # { 'user' => { 'email' => 'a' } } -> [['user[email]', 'a']]
    def flatten(params, prefix = nil)
      params.flat_map do |key, value|
        name = prefix ? "#{prefix}[#{key}]" : key.to_s
        value.is_a?(Hash) ? flatten(value, name) : [[name, value.to_s]]
      end
    end
  end
end
