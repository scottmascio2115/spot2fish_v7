#!/usr/bin/env ruby
# frozen_string_literal: true

# Test for the post-deploy gate (bin/post-deploy-check), run by
# .github/workflows/post-deploy-check.yml.
#
#   ruby script/post_deploy_check_test.rb
#
# Boots the app the way a deploy does (production environment, precompiled
# assets, the Procfile's Puma command) behind a small stand-in for the
# platform's router: it terminates TLS, forwards to Puma over plain HTTP with
# X-Forwarded-Proto, and also listens on plain HTTP. The gate is then run
#
#   * against the healthy app: it must exit 0 with every named check passing;
#   * against one deliberately broken variant per check (the router injects the
#     fault: a 500, a stripped header, a missing asset, the wrong revision...):
#     it must exit non-zero and name exactly the checks that fault breaks.
#
# So a gate that cannot tell a broken release from a healthy one fails here.
#
# Expects what the runtime smoke expects (see script/runtime_smoke.rb): a
# migrated database seeded with script/post_deploy_check/seed.rb, assets
# precompiled with SOURCE_VERSION set to a commit sha (that writes REVISION),
# and the production placeholder environment. Standard library only; nothing
# outside the machine is contacted.

require 'net/http'
require 'open3'
require 'openssl'
require 'socket'
require 'tmpdir'
require_relative 'runtime_smoke/harness'

module PostDeployCheckTest
  extend RuntimeSmoke

  GATE = File.join(RuntimeSmoke::ROOT, 'bin', 'post-deploy-check')
  PAGES = %w[home sign-in spots-index spot].freeze
  # Every check the gate reports. A healthy run must print each one as PASS, so
  # a check that silently stops running is caught too.
  CHECKS = (%w[health revision http-redirect https-no-loop hsts security-headers csp-report-only
               spot-cache robots sitemap] +
            PAGES.flat_map { |page| ["page:#{page}", "prefetch:#{page}", "assets:#{page}"] }).sort.freeze

  Response = Struct.new(:status, :headers, :body)

  # Stand-in for the platform router, with a switchable fault.
  class Router
    attr_reader :https_port, :http_port, :ca_path
    attr_accessor :fault

    def initialize(upstream_port:, dir:)
      @upstream_port = upstream_port
      key, cert = self_signed
      @ca_path = File.join(dir, 'router-ca.pem')
      File.write(@ca_path, cert.to_pem)
      context = OpenSSL::SSL::SSLContext.new
      context.key = key
      context.cert = cert
      tls_tcp = TCPServer.new('127.0.0.1', 0)
      plain = TCPServer.new('127.0.0.1', 0)
      @https_port = tls_tcp.addr[1]
      @http_port = plain.addr[1]
      tls = OpenSSL::SSL::SSLServer.new(tls_tcp, context)
      @threads = [[tls, 'https'], [plain, 'http']].map { |server, scheme| Thread.new { serve(server, scheme) } }
    end

    private

    def self_signed
      key = OpenSSL::PKey::RSA.new(2048)
      cert = OpenSSL::X509::Certificate.new
      cert.version = 2
      cert.serial = 1
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=127.0.0.1')
      cert.public_key = key.public_key
      cert.not_before = Time.now - 60
      cert.not_after = Time.now + 3600
      extensions = OpenSSL::X509::ExtensionFactory.new(cert, cert)
      cert.add_extension(extensions.create_extension('basicConstraints', 'CA:TRUE', true))
      cert.add_extension(extensions.create_extension('subjectAltName', 'IP:127.0.0.1'))
      cert.sign(key, OpenSSL::Digest.new('SHA256'))
      [key, cert]
    end

    def serve(server, scheme)
      loop do
        client = begin
          server.accept
        rescue OpenSSL::SSL::SSLError, SystemCallError
          next
        end
        Thread.new(client) { |socket| handle(socket, scheme) }
      end
    end

    def handle(socket, scheme)
      request_line = socket.gets.to_s
      host = nil
      while (line = socket.gets) && !line.strip.empty?
        host = line.split(':', 2).last.strip if line.downcase.start_with?('host:')
      end
      path = request_line.split[1] || '/'
      response = forward(path, host, scheme)
      response = fault.call(scheme, path, response) || response if fault
      write(socket, response)
    rescue OpenSSL::SSL::SSLError, SystemCallError, IOError
      nil
    ensure
      socket.close unless socket.closed?
    end

    def forward(path, host, scheme)
      request = Net::HTTP::Get.new(path)
      request['Host'] = host if host
      request['X-Forwarded-Proto'] = scheme
      request['Accept-Encoding'] = 'identity'
      upstream = Net::HTTP.new('127.0.0.1', @upstream_port).request(request)
      headers = upstream.each_header.to_h.except('transfer-encoding', 'connection', 'content-length')
      Response.new(upstream.code.to_i, headers, upstream.body.to_s)
    end

    def write(socket, response)
      head = ["HTTP/1.1 #{response.status} Status"]
      response.headers.each { |name, value| head << "#{name}: #{value}" }
      head << "content-length: #{response.body.bytesize}" << 'connection: close'
      socket.write("#{head.join("\r\n")}\r\n\r\n")
      socket.write(response.body)
    end
  end

  # --- fault builders: each returns ->(scheme, path, response) -----------------

  def self.on(matcher, scheme: 'https', &change)
    lambda do |request_scheme, path, response|
      next unless request_scheme == scheme
      next unless matcher === path # rubocop:disable Style/CaseEquality

      change.call(response) || response
    end
  end

  def self.status(code) = ->(_response) { Response.new(code, { 'content-type' => 'text/plain' }, 'broken') }

  def self.without(*names)
    ->(response) { Response.new(response.status, response.headers.except(*names), response.body) }
  end

  def self.with_header(name, value)
    ->(response) { Response.new(response.status, response.headers.merge(name => value), response.body) }
  end

  def self.body(&block) = ->(response) { Response.new(response.status, response.headers, block.call(response.body)) }

  ANY = //
  ASSET = %r{\A/assets/}
  SPOT = %r{\A/fishing-spots/(?!map)[^/?]+\z}
  PREFETCH_META = /<meta name="turbo-prefetch"[^>]*>/
  PAGE_CHECKS = ->(page) { ["page:#{page}", "prefetch:#{page}", "assets:#{page}"] }
  HOME_HEADER_CHECKS = %w[https-no-loop hsts security-headers csp-report-only].freeze

  # name => [fault, the checks it must fail (exactly), extra gate arguments]
  SCENARIOS = {
    'every request is a 500' => [on(ANY, &status(500)), CHECKS - %w[http-redirect]],
    'the app is down (/up is 503)' => [on('/up', &status(503)), %w[health]],
    'plain HTTP is served instead of redirected' =>
      [on(ANY, scheme: 'http') { Response.new(200, { 'content-type' => 'text/html' }, '<html>') }, %w[http-redirect]],
    'plain HTTP redirects with a 302' =>
      [on(ANY, scheme: 'http') { |response| Response.new(302, response.headers, response.body) }, %w[http-redirect]],
    'HTTPS redirects to itself (redirect loop)' =>
      [on('/') { |response| Response.new(301, { 'location' => "https://#{response.headers['x-test-host']}/" }, '') },
       PAGE_CHECKS['home'] + HOME_HEADER_CHECKS],
    'no HSTS header' => [on('/', &without('strict-transport-security')), %w[hsts]],
    'HSTS switched off (max-age=0)' => [on('/', &with_header('strict-transport-security', 'max-age=0')), %w[hsts]],
    'a security header is missing' => [on('/', &without('x-content-type-options')), %w[security-headers]],
    'the CSP report-only header is missing' =>
      [on('/', &without('content-security-policy-report-only')), %w[csp-report-only]],
    'the home page is a 500' => [on('/', &status(500)), PAGE_CHECKS['home'] + HOME_HEADER_CHECKS],
    'the sign-in page is a 500' => [on('/users/sign_in', &status(500)), PAGE_CHECKS['sign-in']],
    'the sign-in page is not HTML' =>
      [on('/users/sign_in', &with_header('content-type', 'application/json')), PAGE_CHECKS['sign-in']],
    'the public spots index is a 500' =>
      [on('/fishing-spots', &status(500)), PAGE_CHECKS['spots-index'] + PAGE_CHECKS['spot'] + %w[spot-cache]],
    'the public spots index lists no spot' =>
      [on('/fishing-spots', &body { |html| html.gsub(%r{/fishing-spots/[a-z0-9-]+"}, '/x"') }),
       PAGE_CHECKS['spot'] + %w[spot-cache]],
    'the public spot page is a 404' => [on(SPOT, &status(404)), PAGE_CHECKS['spot'] + %w[spot-cache]],
    'fingerprinted assets are missing (404)' => [on(ASSET, &status(404)), PAGES.map { |page| "assets:#{page}" }],
    'only the JavaScript bundle is missing' =>
      [on(/\A#{ASSET}.*\.js\z/, &status(404)), PAGES.map { |page| "assets:#{page}" }],
    'assets are served without a long-lived cache header' =>
      [on(ASSET, &with_header('cache-control', 'no-cache')), PAGES.map { |page| "assets:#{page}" }],
    'a page references no fingerprinted stylesheet' =>
      [on('/users/sign_in', &body { |html| html.gsub(/-[0-9a-f]{8,64}\.css/, '.css') }), %w[assets:sign-in]],
    'the turbo-prefetch opt-out is gone from the pages' =>
      [on(ANY, &body { |html| html.gsub(PREFETCH_META, '') }), PAGES.map { |page| "prefetch:#{page}" }],
    'the turbo-prefetch opt-out is switched on' =>
      [on('/', &body { |html| html.gsub(PREFETCH_META, '<meta name="turbo-prefetch" content="true">') }),
       %w[prefetch:home]],
    'the spot page lost its revalidating cache header' =>
      [on(SPOT, &with_header('cache-control', 'max-age=0, private, must-revalidate')), %w[spot-cache]],
    'the spot page is cached for a day' =>
      [on(SPOT, &with_header('cache-control', 'max-age=86400, public')), %w[spot-cache]],
    'the spot page has no ETag' => [on(SPOT, &without('etag')), %w[spot-cache]],
    'robots.txt no longer disallows /up' =>
      [on('/robots.txt', &body { |text| text.gsub(%r{^Disallow: /up$}, '') }), %w[robots]],
    'the sitemap is a 500' => [on('/sitemap.xml', &status(500)), %w[sitemap]],
    'the sitemap is an HTML error page' =>
      [on('/sitemap.xml') { Response.new(200, { 'content-type' => 'text/html' }, '<html>oops</html>') }, %w[sitemap]],
    'the old release is still answering (wrong revision)' => [nil, %w[revision], ['0' * 40]],
    'the release cannot say which commit it is' =>
      [on('/up/revision', &body { '{"revision":"unknown"}' }), %w[revision], :expected],
    'the release has no revision endpoint' => [on('/up/revision', &status(404)), %w[revision], :expected]
  }.freeze

  module_function

  def run
    revision = built_revision
    Dir.mktmpdir('post-deploy-check') do |dir|
      server = RuntimeSmoke::Server.new(name: 'post-deploy-check',
                                        env: { 'HEROKU_BUILD_COMMIT' => nil, 'HEROKU_SLUG_COMMIT' => nil })
      server.start
      router = Router.new(upstream_port: server.port, dir: dir)
      begin
        healthy(router, revision)
        puts "\n#{gate(router, [revision])[:output]}"
        broken(router, revision)
        waiting(router, revision)
        usage
      ensure
        server.kill
      end
    end
    puts "\nPost-deploy gate test passed."
  rescue RuntimeSmoke::Failure => e
    warn "\nFAILED: #{e.message}"
    exit 1
  end

  # The commit `rake revision:write` recorded during assets:precompile.
  def built_revision
    path = File.join(RuntimeSmoke::ROOT, 'REVISION')
    fail!('No REVISION file: precompile assets with SOURCE_VERSION set to a commit sha first.') unless File.file?(path)

    File.read(path).strip
  end

  def healthy(router, revision)
    step('Healthy release: every check passes') do
      [[revision], [revision[0, 12]], []].each do |args|
        result = gate(router, args)
        label = args.empty? ? 'no expected revision' : "expected revision #{args.first}"
        check("exits 0 (#{label})") { result[:status].zero? || fail!("gate failed:\n#{result[:output]}") }
        check('reports every check, each as PASS') { result[:passed] == CHECKS && result[:failed].empty? }
        check('ends with the HEALTHY verdict') { result[:output].include?('post-deploy-check: HEALTHY') }
        check('never prints the host') { !result[:output].include?('127.0.0.1') }
      end
    end
  end

  def broken(router, revision)
    step('Broken releases: the gate exits non-zero and names what broke') do
      SCENARIOS.each do |name, (fault, expected, args)|
        router.fault = fault && with_host(fault, router)
        result = gate(router, args == :expected || args.nil? ? [revision] : args)
        router.fault = nil
        check(name) do
          (result[:status] == 1 && result[:failed] == expected.sort) ||
            fail!("#{name}: expected exit 1 failing #{expected.sort.inspect}, " \
                  "got exit #{result[:status]} failing #{result[:failed].inspect}\n#{result[:output]}")
        end
      end
      wrong_path = gate(router, [], base: "https://127.0.0.1:#{router.https_port}/no-such-app")
      check('a base URL pointing at the wrong path') do
        wrong_path[:status] == 1 && (%w[health revision robots sitemap] + PAGES.map { |page| "page:#{page}" } -
                                     wrong_path[:failed]).empty?
      end
      closed = gate(router, [], base: "https://127.0.0.1:#{RuntimeSmoke.free_port}")
      check('nothing listening at the base URL') { closed[:status] == 1 && closed[:passed] == %w[http-redirect] }
    end
  end

  # A deploy is not live the instant it is triggered: with POST_DEPLOY_WAIT the
  # gate keeps asking until the expected commit answers, and still fails when
  # it never does.
  def waiting(router, revision)
    step('Waiting for the new release to go live') do
      calls = 0
      router.fault = on('/up/revision') do |response|
        calls += 1
        Response.new(200, response.headers, %({"revision":"#{'0' * 40}"})) if calls < 2
      end
      result = gate(router, [revision], env: { 'POST_DEPLOY_WAIT' => '60' })
      router.fault = nil
      check('passes once the old release stops answering') { result[:status].zero? && calls >= 2 }

      started = RuntimeSmoke.monotonic
      result = gate(router, ['0' * 40], env: { 'POST_DEPLOY_WAIT' => '5' })
      check('gives up after the wait and fails on the revision') do
        result[:status] == 1 && result[:failed] == %w[revision] && RuntimeSmoke.monotonic - started >= 5
      end
    end
  end

  def usage
    step('Usage errors exit 2 without making a request') do
      check('no arguments') { run_gate([])[1] == 2 }
      check('a plain-HTTP base URL') { run_gate(['http://127.0.0.1:1'])[1] == 2 }
      check('an expected revision that is not a sha') { run_gate(['https://127.0.0.1:1', 'main; rm -rf'])[1] == 2 }
    end
  end

  # Lets a fault see the host the gate asked for (for the redirect-loop case).
  def with_host(fault, router)
    lambda do |scheme, path, response|
      response.headers['x-test-host'] = "127.0.0.1:#{router.https_port}"
      result = fault.call(scheme, path, response)
      (result || response).headers.delete('x-test-host')
      result
    end
  end

  def gate(router, args, base: "https://127.0.0.1:#{router.https_port}", env: {})
    env = { 'POST_DEPLOY_HTTP_URL' => "http://127.0.0.1:#{router.http_port}", 'POST_DEPLOY_CACERT' => router.ca_path,
            'POST_DEPLOY_RETRIES' => '0', 'EXPECTED_REVISION' => nil, 'POST_DEPLOY_WAIT' => nil }.merge(env)
    output, status = run_gate([base, *args], env)
    { status: status, output: output, passed: names(output, 'PASS'), failed: names(output, 'FAIL') }
  end

  def run_gate(args, env = {})
    output, status = Open3.capture2e(env, GATE, *args)
    [output, status.exitstatus]
  end

  def names(output, verdict)
    output.scan(/^#{verdict}  (\S+)/).flatten.uniq.sort
  end
end

$stdout.sync = true
PostDeployCheckTest.run
