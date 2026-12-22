# frozen_string_literal: true

require 'rails_helper'
require 'webmock/rspec/matchers'

# PublicPageFetcher fetches a URL a member chose. Nothing of the fetcher is
# stubbed here: only DNS (Resolv) and the remote sites (WebMock) are faked.
RSpec.describe PublicPageFetcher do
  include WebMock::API
  include WebMock::Matchers

  let(:public_ip) { '93.184.216.34' }
  let(:url) { 'https://blog.example.test/redfish' }

  around do |example|
    WebMock.enable!
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.allow_net_connect!
    WebMock.reset!
    WebMock.disable!
  end

  # host => addresses. Anything not listed does not resolve.
  def dns(table)
    allow(Resolv).to receive(:getaddresses) { |host| table.fetch(host, []) }
  end

  def fetch(target = url)
    described_class.fetch(target)
  end

  describe 'a public page' do
    before { dns('blog.example.test' => [public_ip]) }

    it 'returns the body and the URL it came from' do
      stub_request(:get, url).to_return(status: 200, body: '<title>Reds</title>')

      expect(fetch).to have_attributes(url: url, body: '<title>Reds</title>')
    end

    it 'returns nil for an error answer' do
      stub_request(:get, url).to_return(status: 500, body: 'nope')

      expect(fetch).to be_nil
    end

    it 'follows a redirect to another public page and reports the final URL' do
      dns('blog.example.test' => [public_ip], 'www.example.test' => ['93.184.216.35'])
      stub_request(:get, url).to_return(status: 302, headers: { 'Location' => 'https://www.example.test/final' })
      stub_request(:get, 'https://www.example.test/final').to_return(status: 200, body: 'moved here')

      expect(fetch).to have_attributes(url: 'https://www.example.test/final', body: 'moved here')
    end

    it 'stops at a redirect whose target is not a URL' do
      stub_request(:get, url).to_return(status: 302, headers: { 'Location' => 'http://exa mple.test/%' })

      expect(fetch).to be_nil
    end

    it 'follows a relative redirect on the same host' do
      stub_request(:get, url).to_return(status: 301, headers: { 'Location' => '/redfish/' })
      stub_request(:get, "#{url}/").to_return(status: 200, body: 'slash')

      expect(fetch.body).to eq('slash')
    end

    it 'gives up after three redirects' do
      4.times do |hop|
        stub_request(:get, "https://blog.example.test/hop#{hop}")
          .to_return(status: 302, headers: { 'Location' => "https://blog.example.test/hop#{hop + 1}" })
      end
      last = stub_request(:get, 'https://blog.example.test/hop4').to_return(status: 200, body: 'too far')

      expect(fetch('https://blog.example.test/hop0')).to be_nil
      expect(last).not_to have_been_requested
    end

    it 'follows exactly three redirects to a page' do
      3.times do |hop|
        stub_request(:get, "https://blog.example.test/hop#{hop}")
          .to_return(status: 302, headers: { 'Location' => "https://blog.example.test/hop#{hop + 1}" })
      end
      stub_request(:get, 'https://blog.example.test/hop3').to_return(status: 200, body: 'three hops')

      expect(fetch('https://blog.example.test/hop0'))
        .to have_attributes(url: 'https://blog.example.test/hop3', body: 'three hops')
      expect(a_request(:any, /.*/)).to have_been_made.times(4)
    end

    it 'returns nil for a 302 with no Location, after one request' do
      first = stub_request(:get, url).to_return(status: 302)

      expect(fetch).to be_nil

      expect(first).to have_been_requested.once
      expect(a_request(:any, /.*/)).to have_been_made.once
    end

    it 'does not follow a Location header on a 404 or a 500' do
      dns('blog.example.test' => [public_ip], 'www.example.test' => ['93.184.216.35'])
      target = 'https://www.example.test/elsewhere'
      elsewhere = stub_request(:get, target).to_return(status: 200, body: 'elsewhere')

      [404, 500].each do |status|
        stub_request(:get, url).to_return(status: status, headers: { 'Location' => target })

        expect(fetch).to be_nil
      end
      expect(elsewhere).not_to have_been_requested
    end

    it 'keeps exactly the first 1,000,000 bytes of a longer body' do
      stub_request(:get, url).to_return(status: 200, body: 'x' * 1_000_001)

      expect(fetch.body.bytesize).to eq(1_000_000)
    end

    it 'stops reading at one megabyte' do
      stub_request(:get, url).to_return(status: 200, body: 'x' * (described_class::MAX_BYTES * 3))

      expect(fetch.body.bytesize).to eq(described_class::MAX_BYTES)
    end

    it 'stops pulling data from the site once it has a megabyte' do
      chunks_read = 0
      response = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(response).to receive(:read_body) do |&block|
        50.times do
          chunks_read += 1
          block.call('x' * 100_000)
        end
      end
      http = instance_double(Net::HTTP, :ipaddr= => nil, :use_ssl= => nil, :open_timeout= => nil,
                                        :read_timeout= => nil, :write_timeout= => nil, :max_retries= => nil)
      allow(http).to receive(:start).and_yield(http)
      allow(http).to receive(:request_get).and_yield(response)
      allow(Net::HTTP).to receive(:new).and_return(http)

      expect(fetch.body.bytesize).to eq(described_class::MAX_BYTES)
      expect(chunks_read).to eq(10)
    end

    it 'never reads the body of an error answer' do
      response = Net::HTTPNotFound.new('1.1', '404', 'Not Found')
      allow(response).to receive(:read_body)
      http = instance_double(Net::HTTP, :ipaddr= => nil, :use_ssl= => nil, :open_timeout= => nil,
                                        :read_timeout= => nil, :write_timeout= => nil, :max_retries= => nil)
      allow(http).to receive(:start).and_yield(http)
      allow(http).to receive(:request_get).and_yield(response)
      allow(Net::HTTP).to receive(:new).and_return(http)

      expect(fetch).to be_nil
      expect(response).not_to have_received(:read_body)
    end

    # A path string, not the URI: given a URI, Net::HTTP takes the Host header
    # from uri.hostname, which drops the brackets of an IPv6 literal.
    it 'asks for the request path as a string, so Net::HTTP sets the Host header' do
      response = Net::HTTPNotFound.new('1.1', '404', 'Not Found')
      http = instance_double(Net::HTTP, :ipaddr= => nil, :use_ssl= => nil, :open_timeout= => nil,
                                        :read_timeout= => nil, :write_timeout= => nil, :max_retries= => nil)
      allow(http).to receive(:start).and_yield(http)
      allow(http).to receive(:request_get).and_yield(response)
      allow(Net::HTTP).to receive(:new).and_return(http)

      fetch

      expect(http).to have_received(:request_get)
        .with('/redfish', hash_including('User-Agent' => described_class::USER_AGENT))
    end

    it 'opens each connection with 5 s timeouts and no retries' do
      stub_request(:get, url).to_return(status: 200, body: 'ok')
      connections = []
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap { |http| connections << http }
      end

      fetch

      expect(connections.size).to eq(1)
      expect(connections.first).to have_attributes(open_timeout: 5, read_timeout: 5, write_timeout: 5, max_retries: 0)
    end

    it 'bounds the whole fetch at 15 seconds' do
      stub_request(:get, url).to_return(status: 200, body: 'ok')
      expect(Timeout).to receive(:timeout).with(15).and_call_original

      expect(fetch.body).to eq('ok')
    end

    it 'gives up on a site that takes longer than the overall time limit' do
      stub_const("#{described_class}::TOTAL_TIMEOUT", 0.2)
      stub_request(:get, url).to_return do
        sleep 1 # sleep-ok: stands in for a slow site; the 0.2 s limit under test cuts it short
        { status: 200, body: 'late' }
      end

      expect { fetch }.to raise_error(Timeout::Error)
    end

    it 'does not go through a proxy configured in the environment' do
      stub_request(:get, url).to_return(status: 200, body: 'ok')
      allow(Net::HTTP).to receive(:new).and_call_original

      fetch

      expect(Net::HTTP).to have_received(:new).with('blog.example.test', 443, nil)
    end
  end

  # The name is resolved once and the connection goes to that address, so a
  # DNS answer that changes afterwards (rebinding) is never consulted.
  describe 'connecting to the address it checked' do
    it 'pins the connection to the checked address and resolves each host once' do
      answers = [[public_ip], ['127.0.0.1']]
      allow(Resolv).to receive(:getaddresses).with('blog.example.test') { answers.shift || ['127.0.0.1'] }
      stub_request(:get, url).to_return(status: 200, body: 'ok')
      connections = []
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap { |http| connections << http }
      end

      expect(fetch.body).to eq('ok')

      expect(connections.map(&:ipaddr)).to eq([public_ip])
      expect(connections.map(&:address)).to eq(['blog.example.test'])
      expect(Resolv).to have_received(:getaddresses).once
    end

    # Over a real socket: the name below exists in no DNS, so the request can
    # only arrive if the connection was made to the address the check returned,
    # with the name kept for the Host header. (The blocklist is emptied so the
    # stand-in server can live on loopback.)
    it 'really connects to the checked address, sending the name as Host' do
      WebMock.allow_net_connect!
      stub_const("#{described_class}::BLOCKED_RANGES", [])
      server = TCPServer.new('127.0.0.1', 0)
      seen = Queue.new
      thread = Thread.new do
        client = server.accept
        request = +''
        request << client.readpartial(4096) until request.include?("\r\n\r\n")
        seen << request
        client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
        client.close
      end
      dns('pinned.example.invalid' => ['127.0.0.1'])

      page = fetch("http://pinned.example.invalid:#{server.addr[1]}/page")

      expect(page.body).to eq('ok')
      expect(seen.pop).to include("Host: pinned.example.invalid:#{server.addr[1]}")
    ensure
      thread&.kill
      server&.close
    end

    it 'prefers an IPv4 address when the host has both' do
      dns('blog.example.test' => ['2606:2800:220:1:248:1893:25c8:1946', public_ip])

      expect(described_class.new.public_address('blog.example.test')).to eq(public_ip)
    end
  end

  describe 'redirects to somewhere that is not public' do
    before { dns('blog.example.test' => [public_ip], 'internal.example.test' => ['10.0.0.5']) }

    {
      'the loopback address' => 'http://127.0.0.1/admin',
      'this host by name' => 'http://localhost:3000/',
      'the cloud metadata address' => 'http://169.254.169.254/latest/meta-data/',
      'a name that resolves to a private address' => 'https://internal.example.test/',
      'IPv6 loopback' => 'http://[::1]/',
      'an IPv4-mapped IPv6 loopback address' => 'http://[::ffff:127.0.0.1]/',
      'an IPv4-compatible metadata literal (::a9fe:a9fe)' => 'http://[::a9fe:a9fe]/',
      'a name that resolves to IPv4-compatible metadata (::169.254.169.254)' => 'https://compat.example.test/',
      'a file URL' => 'file:///etc/passwd',
      'a gopher URL' => 'gopher://blog.example.test:70/_x',
      'an ftp URL' => 'ftp://blog.example.test/file'
    }.each do |description, location|
      it "does not follow a redirect to #{description}" do
        allow(Resolv).to receive(:getaddresses).and_call_original
        dns_table = { 'blog.example.test' => [public_ip], 'internal.example.test' => ['10.0.0.5'],
                      'localhost' => ['127.0.0.1'], '127.0.0.1' => ['127.0.0.1'],
                      '169.254.169.254' => ['169.254.169.254'], '::1' => ['::1'],
                      '::ffff:127.0.0.1' => ['::ffff:127.0.0.1'],
                      'compat.example.test' => ['::169.254.169.254'] }
        dns(dns_table)
        first = stub_request(:get, url).to_return(status: 302, headers: { 'Location' => location })

        expect(fetch).to be_nil

        expect(first).to have_been_requested.once
        expect(a_request(:any, /.*/)).to have_been_made.once
      end
    end
  end

  describe 'addresses it will not connect to' do
    {
      'loopback' => '127.0.0.1',
      'loopback, anywhere in 127/8' => '127.8.8.8',
      'the unspecified address' => '0.0.0.0',
      '10/8' => '10.0.0.5',
      '172.16/12' => '172.16.4.4',
      '192.168/16' => '192.168.1.20',
      'carrier-grade NAT' => '100.64.1.1',
      'link-local (cloud metadata)' => '169.254.169.254',
      'multicast' => '224.0.0.1',
      'reserved space' => '240.0.0.1',
      'broadcast' => '255.255.255.255',
      'IPv6 loopback' => '::1',
      'the IPv6 unspecified address' => '::',
      'IPv6 unique-local' => 'fd00::1',
      'IPv6 link-local' => 'fe80::1',
      'IPv4-mapped loopback' => '::ffff:127.0.0.1',
      'IPv4-mapped private' => '::ffff:10.0.0.5',
      'IPv4-compatible loopback (::127.0.0.1)' => '::127.0.0.1',
      'IPv4-compatible metadata (::169.254.169.254)' => '::169.254.169.254',
      'IPv4-compatible private (::10.0.0.1)' => '::10.0.0.1',
      'IPv4-compatible public (::8.8.8.8)' => '::8.8.8.8',
      'IPv4-translated loopback (::ffff:0:7f00:1)' => '::ffff:0:7f00:1',
      'IPv4-translated metadata (::ffff:0:a9fe:a9fe)' => '::ffff:0:a9fe:a9fe',
      'IPv4-translated public (::ffff:0:808:808)' => '::ffff:0:808:808',
      'NAT64 wrapping loopback' => '64:ff9b::7f00:1',
      '6to4 wrapping a private address' => '2002:0a00:0005::1',
      'something that is not an address' => 'not-an-ip'
    }.each do |description, address|
      it "refuses #{description} (#{address})" do
        dns('blog.example.test' => [address])

        expect(fetch).to be_nil
        expect(described_class.public_host?('blog.example.test')).to be(false)
        expect(described_class.new.public_address('blog.example.test')).to be_nil
        expect(a_request(:any, /.*/)).not_to have_been_made
      end
    end

    it 'refuses a host with one public and one private address' do
      dns('blog.example.test' => [public_ip, '10.0.0.5'])

      expect(fetch).to be_nil
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'refuses a host that does not resolve' do
      dns({})

      expect(fetch).to be_nil
    end

    it 'refuses a host whose lookup fails' do
      allow(Resolv).to receive(:getaddresses).and_raise(Resolv::ResolvError)

      expect(fetch).to be_nil
    end

    # Other spellings of an address. Some resolvers read them as one, so they
    # are refused by their shape and never looked up, whatever a lookup says.
    %w[http://2130706433/ http://0177.0.0.1/ http://0x7f.0.0.1/ http://127.1/ http://0x7f000001/
       http://017700000001/ http://1.0x7f.0.1/ http://127.0.0.1./].each do |disguised|
      it "refuses the disguised loopback URL #{disguised}" do
        allow(Resolv).to receive(:getaddresses).and_return([public_ip])

        expect(fetch(disguised)).to be_nil
        expect(a_request(:any, /.*/)).not_to have_been_made
      end
    end

    it 'never looks up a name that is shaped like an address' do
      allow(Resolv).to receive(:getaddresses).and_return([public_ip])

      fetch('http://0177.0.0.1/')
      fetch('http://2130706433/')

      expect(Resolv).not_to have_received(:getaddresses)
    end

    it 'never looks up an IPv6 literal' do
      allow(Resolv).to receive(:getaddresses).and_return([public_ip])

      expect(fetch('http://[::1]/')).to be_nil
      expect(fetch('http://[fd00::1]/')).to be_nil

      expect(Resolv).not_to have_received(:getaddresses)
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'refuses IPv4-mapped private (::ffff:10.0.0.1) as a DNS answer and as a URL literal' do
      dns('blog.example.test' => ['::ffff:10.0.0.1'])

      expect(described_class.public_host?('blog.example.test')).to be(false)
      expect(fetch).to be_nil

      allow(Resolv).to receive(:getaddresses).and_return([public_ip])

      expect(fetch('http://[::ffff:10.0.0.1]/')).to be_nil
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'refuses IPv4-compatible and IPv4-translated URL literals without looking anything up' do
      allow(Resolv).to receive(:getaddresses).and_return([public_ip])
      stub_request(:any, /.*/).to_return(status: 200, body: 'should not be fetched')

      %w[http://[::127.0.0.1]/ http://[::a9fe:a9fe]/ http://[::ffff:0:a9fe:a9fe]/].each do |literal|
        expect(fetch(literal)).to be_nil
      end

      expect(Resolv).not_to have_received(:getaddresses)
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'refuses a URL with an empty host without looking anything up' do
      allow(Resolv).to receive(:getaddresses).and_return([public_ip])
      stub_request(:any, /.*/).to_return(status: 200, body: 'should not be fetched')

      expect(fetch('http:///path')).to be_nil
      expect(fetch('https://:443/x')).to be_nil

      expect(Resolv).not_to have_received(:getaddresses)
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'accepts ordinary public addresses' do
      # ::ffff:8.8.8.8 is IPv4-mapped: unwrapped to 8.8.8.8, so it stays public.
      %w[93.184.216.34 8.8.8.8 2606:4700:4700::1111 ::ffff:8.8.8.8].each do |address|
        dns('blog.example.test' => [address])

        expect(described_class.public_host?('blog.example.test')).to be(true)
      end
    end
  end

  it 'returns nil for a URL that is not http(s) or does not parse' do
    dns('blog.example.test' => [public_ip])

    ['ftp://blog.example.test/x', 'javascript:alert(1)', 'https://exa mple.test/a b', '', nil].each do |bad|
      expect(fetch(bad)).to be_nil
    end
    expect(a_request(:any, /.*/)).not_to have_been_made
  end
end
