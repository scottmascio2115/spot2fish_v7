# frozen_string_literal: true

# Shared plumbing for the runtime smoke stages (script/runtime_smoke.rb).
#
# Standard library only, and run with plain `ruby`, so the checks themselves do
# not depend on the gems they are checking. The app under test is started as a
# child process with the exact command the Procfile uses.

require 'fileutils'
require 'io/wait'
require 'net/http'
require 'securerandom'
require 'socket'
require 'timeout'
require 'uri'

module RuntimeSmoke
  ROOT = File.expand_path('../..', __dir__)
  LOG_DIR = File.join(ROOT, 'tmp', 'runtime_smoke')

  class Failure < StandardError; end

  module_function

  def check(description)
    result = yield
    raise Failure, description unless result

    puts "  ok   #{description}"
    result
  end

  def fail!(message)
    raise Failure, message
  end

  def step(title)
    puts "\n== #{title}"
    yield
  end

  # Polls the block until it returns something truthy or the deadline passes.
  def wait_until(seconds, interval: 0.2)
    deadline = monotonic + seconds
    loop do
      result = yield
      return result if result
      return nil if monotonic > deadline

      sleep interval
    end
  end

  def monotonic
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  # Runs the block with ENV changed as given (nil removes a variable), then
  # puts the previous values back.
  def with_env(changes)
    previous = changes.to_h { |key, _| [key, ENV.fetch(key, nil)] }
    changes.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| ENV[key] = value }
  end

  def free_port
    server = TCPServer.new('127.0.0.1', 0)
    server.addr[1]
  ensure
    server&.close
  end

  # The version Gemfile.lock resolved for a gem, so the checks follow the
  # lockfile instead of hard-coding a number.
  def locked_version(gem_name)
    line = File.readlines(File.join(ROOT, 'Gemfile.lock')).find { |l| l =~ /\A {4}#{Regexp.escape(gem_name)} \(/ }
    fail!("#{gem_name} is not in Gemfile.lock") unless line

    line[/\((.+)\)/, 1]
  end

  # A Puma process started the way a deploy starts it:
  # `bundle exec puma -C config/puma.rb` (the Procfile `web` line), production
  # environment, PORT from the platform.
  class Server
    BOOT_TIMEOUT = 120

    attr_reader :port, :pid, :log_path, :status

    def initialize(name:, env: {})
      FileUtils.mkdir_p(LOG_DIR)
      @port = RuntimeSmoke.free_port
      @log_path = File.join(LOG_DIR, "#{name}.log")
      File.write(@log_path, '')
      @env = { 'RAILS_ENV' => 'production', 'PORT' => @port.to_s, 'WEB_CONCURRENCY' => nil }.merge(env)
    end

    def start
      # The Procfile's `web` command, word for word. The child inherits this
      # process's environment, so the server's variables are set around the
      # spawn (stages start servers one at a time, from the main thread).
      File.open(@log_path, 'a') do |log_file|
        @pid = RuntimeSmoke.with_env(@env) do
          Process.spawn('bundle', 'exec', 'puma', '-C', 'config/puma.rb',
                        chdir: ROOT, out: log_file, err: log_file, pgroup: true)
        end
      end
      booted = RuntimeSmoke.wait_until(BOOT_TIMEOUT, interval: 0.5) { exited? || up? }
      RuntimeSmoke.fail!("Puma did not come up within #{BOOT_TIMEOUT}s:\n#{log}") unless booted && !exited?
      self
    end

    def up?
      get('/up').code == '200'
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

    # Requests look like the ones the platform router forwards: plain HTTP to
    # the dyno with X-Forwarded-Proto set. Pass `forwarded_proto: nil` to send
    # a bare request.
    def get(path, headers: {}, forwarded_proto: 'https')
      request(Net::HTTP::Get.new(path), headers, forwarded_proto)
    end

    def post(path, body:, headers: {}, forwarded_proto: 'https')
      req = Net::HTTP::Post.new(path)
      req.body = body
      req['Content-Type'] ||= 'application/x-www-form-urlencoded'
      request(req, headers, forwarded_proto)
    end

    def http
      Net::HTTP.new('127.0.0.1', @port).tap do |h|
        h.open_timeout = 5
        h.read_timeout = 30
      end
    end

    def signal(name)
      Process.kill(name, @pid)
    end

    # Sends SIGTERM (what the platform sends on restart, deploy and scale-down)
    # and waits for the process to go. Returns the seconds it took, or nil if
    # it was still running at the deadline (it is then killed).
    def terminate(timeout:)
      started = RuntimeSmoke.monotonic
      signal('TERM')
      gone = RuntimeSmoke.wait_until(timeout, interval: 0.1) { exited? }
      return RuntimeSmoke.monotonic - started if gone

      kill
      nil
    end

    def kill
      return if @pid.nil? || exited?

      Process.kill('KILL', -Process.getpgid(@pid))
      Process.wait(@pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end

    private

    def request(req, headers, forwarded_proto)
      req['X-Forwarded-Proto'] = forwarded_proto if forwarded_proto
      headers.each { |key, value| req[key] = value }
      http.request(req)
    end
  end

  # Just enough of RFC 6455 to open the Action Cable socket and read the text
  # frames the server sends. Server-to-client frames are never masked.
  class WebSocket
    def initialize(port:, path: '/cable')
      @socket = TCPSocket.new('127.0.0.1', port)
      @socket.write(handshake(port, path))
      @status_line = @socket.gets.to_s
      nil until @socket.gets.to_s.strip.empty?
    end

    def upgraded?
      @status_line.include?(' 101 ')
    end

    attr_reader :status_line

    # Client frames must be masked.
    def send_text(text)
      payload = text.b
      mask = SecureRandom.random_bytes(4)
      header = [0x81].pack('C')
      header << if payload.bytesize < 126
                  [0x80 | payload.bytesize].pack('C')
                else
                  [0x80 | 126, payload.bytesize].pack('Cn')
                end
      masked = payload.bytes.each_with_index.map { |byte, i| byte ^ mask.getbyte(i % 4) }.pack('C*')
      @socket.write(header + mask + masked)
    end

    # Reads text frames until one satisfies the block; returns it, or nil when
    # the time runs out.
    def wait_for(seconds)
      Timeout.timeout(seconds) do
        loop do
          text = read_frame
          return text if text && yield(text)
        end
      end
    rescue Timeout::Error, EOFError, SystemCallError
      nil
    end

    def close
      @socket.close
    rescue IOError
      nil
    end

    private

    def handshake(port, path)
      [
        "GET #{path} HTTP/1.1",
        "Host: 127.0.0.1:#{port}",
        'Upgrade: websocket',
        'Connection: Upgrade',
        "Sec-WebSocket-Key: #{[SecureRandom.random_bytes(16)].pack('m0')}",
        'Sec-WebSocket-Version: 13',
        'Sec-WebSocket-Protocol: actioncable-v1-json',
        # Action Cable only accepts the app's own origin in production; behind
        # the router that origin is https.
        "Origin: https://127.0.0.1:#{port}",
        'X-Forwarded-Proto: https',
        '', ''
      ].join("\r\n")
    end

    def read_frame
      first, second = read_exactly(2).unpack('CC')
      length = second & 0x7f
      length = read_exactly(2).unpack1('n') if length == 126
      length = read_exactly(8).unpack1('Q>') if length == 127
      payload = length.zero? ? +'' : read_exactly(length)
      (first & 0x0f) == 1 ? payload.force_encoding('UTF-8') : nil
    end

    # IO#read(n) returns short or nil when the peer closes; raise instead so a
    # dropped socket ends the wait.
    def read_exactly(count)
      data = @socket.read(count)
      raise EOFError, 'socket closed' if data.nil? || data.bytesize < count

      data
    end
  end
end
