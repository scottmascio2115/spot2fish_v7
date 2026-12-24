# frozen_string_literal: true

require 'openssl'
require 'socket'

# A TLS endpoint with a self-signed certificate in front of a plain TCP server
# (spec/redis/tls_spec.rb puts it in front of Redis).
# Terminates TLS and relays the bytes both ways.
class SelfSignedTlsRelay
  attr_reader :port

  def initialize(upstream_host, upstream_port)
    @upstream = [upstream_host, upstream_port]
    tcp = TCPServer.new('127.0.0.1', 0)
    @port = tcp.addr[1]
    @server = OpenSSL::SSL::SSLServer.new(tcp, context)
    @threads = []
    @acceptor = Thread.new { accept_loop }
  end

  def stop
    @acceptor.kill
    @threads.each(&:kill)
    @server.close
  end

  private

  def context
    key = OpenSSL::PKey::RSA.new(2048)
    OpenSSL::SSL::SSLContext.new.tap do |ctx|
      ctx.cert = self_signed_certificate(key)
      ctx.key = key
    end
  end

  def self_signed_certificate(key) # rubocop:disable Metrics/AbcSize -- a straight list of setters for one throwaway test certificate
    OpenSSL::X509::Certificate.new.tap do |cert|
      cert.version = 2
      cert.serial = 1
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=self-signed.invalid')
      cert.public_key = key.public_key
      cert.not_before = Time.now - 60 # rubocop:disable Rails/TimeZone -- a certificate validity instant; the time zone does not change it
      cert.not_after = Time.now + 3600 # rubocop:disable Rails/TimeZone -- a certificate validity instant; the time zone does not change it
      cert.sign(key, OpenSSL::Digest.new('SHA256'))
    end
  end

  def accept_loop
    loop do
      client = begin
        @server.accept
      rescue OpenSSL::SSL::SSLError, SystemCallError
        next # a client that refused the certificate
      end
      upstream = TCPSocket.new(*@upstream)
      @threads << Thread.new { pump(client, upstream) }
      @threads << Thread.new { pump(upstream, client) }
    end
  end

  def pump(from, to)
    loop { to.write(from.readpartial(16_384)) }
  rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
    [from, to].each { |io| io.close unless io.closed? }
  end
end
