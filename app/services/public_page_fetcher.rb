# frozen_string_literal: true

require 'net/http'
require 'resolv'
require 'ipaddr'
require 'timeout'

# Fetches a web page a member linked to, without letting the link reach
# anything but the public internet.
#
# The URL is attacker-chosen, and so is every redirect the remote site answers
# with, and so is what the site's DNS says from one moment to the next. So for
# the first URL and again for every redirect:
#
#   * only http and https are followed;
#   * the host is resolved once, here; every address it resolves to must be
#     public (see BLOCKED_RANGES), otherwise nothing is requested;
#   * the connection is made to the address that was just checked (Net::HTTP's
#     `ipaddr`), never by resolving the name a second time. The name is still
#     used for the Host header, SNI and certificate verification. A DNS answer
#     that changes between the check and the fetch therefore changes nothing.
#
# Limits: MAX_REDIRECTS hops; the body is read as it arrives and reading stops
# at MAX_BYTES (after decompression), so a huge or endless response is never
# held in memory; each connect and read has its own timeout and the whole fetch
# has TOTAL_TIMEOUT, so a site that trickles bytes cannot hold a worker.
#
# Returns a Page (the final URL and up to MAX_BYTES of body) for a 2xx answer,
# or nil for anything it will not or cannot fetch. Network errors are raised
# for the caller to log.
class PublicPageFetcher
  Page = Struct.new(:url, :body)

  MAX_REDIRECTS = 3
  MAX_BYTES = 1_000_000
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 5
  TOTAL_TIMEOUT = 15
  USER_AGENT = 'Spot2FishBot/1.0 (+https://spot2fish.com)'

  # Everything that is not the public internet: this host, private and
  # carrier-grade NAT networks, link-local (cloud metadata lives there),
  # multicast and reserved space, and the IPv6 ranges that wrap an IPv4
  # address (NAT64, 6to4, Teredo), which could smuggle one of the above.
  # The deprecated IPv4-compatible (::/96, "::a.b.c.d") and IPv4-translated
  # (::ffff:0:0:0/96, RFC 2765) forms also wrap an IPv4 address; both ranges
  # are blocked whole, whatever address they wrap. ::/128 and ::1/128 sit
  # inside ::/96 and stay listed as the named cases.
  # IPv4-mapped IPv6 addresses (::ffff:0:0/96) are unwrapped and checked as IPv4.
  BLOCKED_RANGES = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12
    192.0.0.0/24 192.168.0.0/16 198.18.0.0/15 224.0.0.0/4 240.0.0.0/4
    ::/128 ::1/128 ::/96 ::ffff:0:0:0/96 64:ff9b::/96 64:ff9b:1::/48 100::/64
    2001::/32 2002::/16 fc00::/7 fe80::/10 fec0::/10 ff00::/8
  ].map { |range| IPAddr.new(range) }.freeze

  def self.fetch(url)
    new.fetch(url)
  end

  # True when `host` resolves, and only to public addresses.
  def self.public_host?(host)
    new.public_address(host).present?
  end

  def fetch(url)
    Timeout.timeout(TOTAL_TIMEOUT) { follow(url) }
  end

  # A host whose last label is a number ("2130706433", "0177.0.0.1", "0x7f.1",
  # "127.0.0.1.") is an address in some spelling, never a domain name. Only the
  # plain forms IPAddr reads are taken; the others are read differently by
  # different resolvers, so they are never looked up.
  NUMERIC_HOST = /(?:\A|\.)(?:\d+|0x\h*)\.?\z/i

  # The address to connect to for `host`, or nil when the name does not
  # resolve or any of its addresses is not public.
  def public_address(host)
    addresses = resolve(host)
    return if addresses.empty? || addresses.any? { |address| blocked?(address) }

    # IPv4 first: not every host this runs on has an IPv6 route.
    addresses.min_by { |address| address.ipv4? ? 0 : 1 }.to_s
  end

  private

  def follow(url)
    (MAX_REDIRECTS + 1).times do
      uri = http_uri(url)
      address = uri && public_address(uri.hostname)
      return unless address

      response, body = get(uri, address)
      return Page.new(uri.to_s, body) if response.is_a?(Net::HTTPSuccess)

      url = redirect_target(uri, response)
    end
    nil
  end

  # Where a redirect answer points, as an absolute URL; nil for anything else.
  def redirect_target(uri, response)
    return unless response.is_a?(Net::HTTPRedirection) && response['location'].present?

    URI.join(uri, response['location']).to_s
  rescue URI::InvalidURIError
    nil
  end

  def resolve(host)
    host = host.to_s
    return [parse_address(host)] if host.include?(':') || host.match?(NUMERIC_HOST)

    Resolv.getaddresses(host).map { |address| parse_address(address) }
  rescue Resolv::ResolvError
    []
  end

  def http_uri(url)
    uri = URI.parse(url.to_s)
    uri if uri.is_a?(URI::HTTP) && uri.hostname.present?
  rescue URI::InvalidURIError
    nil
  end

  # An address that does not parse is treated as blocked (nil is never public).
  def parse_address(address)
    parsed = IPAddr.new(address)
    parsed.ipv4_mapped? ? parsed.native : parsed
  rescue IPAddr::Error
    IPAddr.new('0.0.0.0')
  end

  def blocked?(address)
    BLOCKED_RANGES.any? { |range| range.include?(address) }
  end

  # One GET to `address`, speaking to it as `uri.hostname`. Returns the
  # response and at most MAX_BYTES of its body.
  def get(uri, address)
    body = +''
    response = nil
    catch(:enough) do
      connection(uri, address).start do |http|
        http.request_get(uri.request_uri, 'User-Agent' => USER_AGENT) { |answer| read_capped(response = answer, body) }
      end
    end
    [response, body.byteslice(0, MAX_BYTES)]
  end

  # Reads a successful answer's body into `body` as it arrives and abandons
  # the connection (`throw`) as soon as there is enough, or at once for an
  # answer whose body is of no interest.
  def read_capped(answer, body)
    throw :enough unless answer.is_a?(Net::HTTPSuccess)

    answer.read_body do |chunk|
      body << chunk
      throw :enough if body.bytesize >= MAX_BYTES
    end
  end

  def connection(uri, address)
    # The explicit nil proxy keeps http_proxy/https_proxy in the environment
    # from rerouting the request past the address check.
    http = Net::HTTP.new(uri.hostname, uri.port, nil)
    http.ipaddr = address
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = OPEN_TIMEOUT
    http.read_timeout = READ_TIMEOUT
    http.write_timeout = READ_TIMEOUT
    http.max_retries = 0
    http
  end
end
