# frozen_string_literal: true

require 'rails_helper'
require 'turbo/broadcastable/test_helper'
require 'webmock/rspec/matchers'

# UnfurlLinkJob fetches a URL a member typed, from inside the app's network.
# spec/jobs/unfurl_link_job_spec.rb stubs the job's own `unfurlable?` and
# `fetch_metadata`, so it cannot notice the SSRF guard or the parsing breaking.
# Here nothing of the job is stubbed: only DNS (Resolv) and the remote site
# (WebMock) are faked.
RSpec.describe UnfurlLinkJob, type: :job do
  include Turbo::Broadcastable::TestHelper
  include WebMock::API
  include WebMock::Matchers

  let(:url)  { 'https://blog.example.test/redfish' }
  let(:post) { create(:post, body: 'Read this', link_url: url) }
  let(:html) do
    <<~HTML
      <html><head>
        <title>Plain title</title>
        <meta property="og:title" content="Redfish on the flats">
        <meta property="og:description" content="Where and when">
        <meta property="og:image" content="https://blog.example.test/og.jpg">
      </head><body>hello</body></html>
    HTML
  end

  around do |example|
    WebMock.enable!
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.allow_net_connect!
    WebMock.reset!
    WebMock.disable!
  end

  def resolves_to(*addresses)
    allow(Resolv).to receive(:getaddresses).with('blog.example.test').and_return(addresses)
  end

  def run
    described_class.new.perform(post.id)
  end

  context 'when the host resolves to a public address' do
    before { resolves_to('93.184.216.34') }

    it 'fetches the page once and stores its Open Graph card' do
      page = stub_request(:get, url).to_return(status: 200, body: html)

      run

      expect(page).to have_been_requested.once
      expect(post.reload).to have_attributes(link_title: 'Redfish on the flats', link_description: 'Where and when',
                                             link_image_url: 'https://blog.example.test/og.jpg')
    end

    it 'identifies itself to the site' do
      page = stub_request(:get, url).with(headers: { 'User-Agent' => %r{\ASpot2FishBot/} })
                                    .to_return(status: 200, body: html)

      run

      expect(page).to have_been_requested.once
    end

    it 'falls back to the <title> and to name= meta tags' do
      stub_request(:get, url).to_return(
        status: 200,
        body: '<html><head><title>  Plain title </title><meta name="og:description" content="By name"></head></html>'
      )

      run

      expect(post.reload).to have_attributes(link_title: 'Plain title', link_description: 'By name',
                                             link_image_url: nil)
    end

    it 'truncates a huge field to 500 characters' do
      stub_request(:get, url).to_return(
        status: 200, body: %(<meta property="og:title" content="#{'x' * 2_000}">)
      )

      run

      expect(post.reload.link_title.length).to eq(500)
    end

    it 'reads only the first megabyte of a response' do
      late = %(<meta property="og:title" content="Past the cap">)
      stub_request(:get, url).to_return(status: 200, body: "<html>#{' ' * described_class::MAX_BYTES}#{late}")

      run

      expect(post.reload.link_title).to be_nil
    end

    it 'stores nothing and broadcasts nothing when the site answers with an error' do
      stub_request(:get, url).to_return(status: 500, body: html)

      expect { run }.not_to(change { post.reload.attributes })
      assert_no_turbo_stream_broadcasts(post)
    end

    it 'stores nothing when the page has no title or Open Graph tags' do
      stub_request(:get, url).to_return(status: 200, body: '<html><body>nothing here</body></html>')

      expect { run }.not_to(change { post.reload.attributes })
    end

    it 'logs and swallows a network failure, leaving the post as it was' do
      stub_request(:get, url).to_timeout
      allow(Rails.logger).to receive(:warn)

      expect { run }.not_to raise_error

      expect(Rails.logger).to have_received(:warn).with(a_string_including("UnfurlLinkJob failed for post #{post.id}"))
      expect(post.reload.link_title).to be_nil
    end
  end

  # A site can answer with a redirect, so the guard has to hold for where the
  # link leads, not only for where it starts.
  describe 'a public link that redirects into the app\'s own network' do
    before do
      allow(Resolv).to receive(:getaddresses) do |host|
        { 'blog.example.test' => ['93.184.216.34'], '127.0.0.1' => ['127.0.0.1'],
          '169.254.169.254' => ['169.254.169.254'], 'intranet.example.test' => ['10.0.0.5'] }.fetch(host, [])
      end
    end

    %w[http://127.0.0.1:3000/admin http://169.254.169.254/latest/meta-data/
       https://intranet.example.test/].each do |target|
      it "does not fetch #{target} and stores nothing" do
        internal = stub_request(:get, target).to_return(status: 200, body: '<title>internal secret</title>')
        stub_request(:get, url).to_return(status: 302, headers: { 'Location' => target })

        run

        expect(internal).not_to have_been_requested
        expect(post.reload.link_title).to be_nil
      end
    end
  end

  # og:image ends up in an <img src>, and comes from somebody else's page.
  describe 'the preview image' do
    before { resolves_to('93.184.216.34') }

    def unfurl_with_image(content)
      stub_request(:get, url).to_return(
        status: 200, body: %(<title>T</title><meta property="og:image" content="#{content}">)
      )
      run
      post.reload.link_image_url
    end

    it 'resolves a relative og:image against the page' do
      expect(unfurl_with_image('/img/og.jpg')).to eq('https://blog.example.test/img/og.jpg')
    end

    it 'resolves a relative og:image against the page a redirect led to' do
      allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
      stub_request(:get, url).to_return(status: 301, headers: { 'Location' => 'https://cdn.example.test/a/b' })
      stub_request(:get, 'https://cdn.example.test/a/b').to_return(
        status: 200, body: '<title>T</title><meta property="og:image" content="og.jpg">'
      )

      run

      expect(post.reload.link_image_url).to eq('https://cdn.example.test/a/og.jpg')
    end

    ['javascript:alert(1)', 'data:image/png;base64,AAAA', 'ht tp://x', "https://blog.example.test/#{'a' * 600}.jpg"]
      .each do |bad|
      it "drops #{bad.truncate(40).inspect} but keeps the rest of the card" do
        expect(unfurl_with_image(bad)).to be_nil
        expect(post.link_title).to eq('T')
      end
    end
  end

  # The guard against server-side request forgery: a member must not be able to
  # make the app fetch from its own network.
  describe 'refusing to fetch from a non-public address' do
    {
      'the loopback address' => ['127.0.0.1'],
      'IPv6 loopback' => ['::1'],
      'a private 10.x address' => ['10.0.0.5'],
      'a private 192.168.x address' => ['192.168.1.20'],
      'a private 172.16.x address' => ['172.16.4.4'],
      'the cloud metadata address (link-local)' => ['169.254.169.254'],
      'a public address AND a private one' => ['93.184.216.34', '10.0.0.5'],
      'something that is not an IP address' => ['not-an-ip'],
      'nothing at all' => []
    }.each do |description, addresses|
      it "makes no request when the host resolves to #{description}" do
        resolves_to(*addresses)

        run

        expect(a_request(:any, /.*/)).not_to have_been_made
        expect(post.reload.link_title).to be_nil
      end
    end

    it 'makes no request when the name cannot be resolved' do
      allow(Resolv).to receive(:getaddresses).and_raise(Resolv::ResolvError)

      run

      expect(a_request(:any, /.*/)).not_to have_been_made
    end
  end

  describe 'links it must not fetch at all' do
    before { allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34']) }

    it 'ignores a link that is not http(s)' do
      post.update_columns(link_url: 'ftp://blog.example.test/file', link_provider: 'web')

      run

      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'ignores a link that does not parse' do
      post.update_columns(link_url: 'https://exa mple.test/a b', link_provider: 'web')

      expect { run }.not_to raise_error
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'ignores a video link (those are embedded, never fetched)' do
      video = create(:post, link_url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ')

      described_class.new.perform(video.id)

      expect(video.link_provider).to eq('youtube')
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'does nothing for a post without a link, or one that is gone' do
      expect { described_class.new.perform(create(:post).id) }.not_to raise_error
      expect { described_class.new.perform(-1) }.not_to raise_error
      expect(a_request(:any, /.*/)).not_to have_been_made
    end
  end
end
