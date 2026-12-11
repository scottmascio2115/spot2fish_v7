# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AllowedHosts do
  describe '.parse' do
    it 'returns nothing when the variable is unset or blank, so host checking stays off' do
      expect(described_class.parse(nil)).to eq([])
      expect(described_class.parse('')).to eq([])
      expect(described_class.parse(' , ,')).to eq([])
    end

    it 'splits on commas and trims whitespace' do
      expect(described_class.parse('www.example.com, example.com ,app-123.herokuapp.com'))
        .to eq(%w[www.example.com example.com app-123.herokuapp.com])
    end

    it 'lower-cases and de-duplicates' do
      expect(described_class.parse('WWW.Example.com,www.example.com')).to eq(%w[www.example.com])
    end

    it 'keeps a leading dot (domain plus subdomains) and accepts the *. spelling for it' do
      expect(described_class.parse('.herokuapp.com,*.example.com')).to eq(%w[.herokuapp.com .example.com])
    end

    it 'drops a scheme, port, path or trailing dot pasted in by mistake' do
      expect(described_class.parse('https://www.example.com/, example.com:443, app.example.com./up?x=1'))
        .to eq(%w[www.example.com example.com app.example.com])
    end

    it 'ignores entries with no hostname in them' do
      expect(described_class.parse('https://, ., *., www.example.com')).to eq(%w[www.example.com])
    end
  end

  describe '.from_env' do
    it 'reads ALLOWED_HOSTS' do
      expect(described_class.from_env('ALLOWED_HOSTS' => 'a.example.com,b.example.com'))
        .to eq(%w[a.example.com b.example.com])
    end

    it 'is empty when the variable is missing' do
      expect(described_class.from_env({})).to eq([])
    end
  end

  # The parsed list driving Rails' own middleware, wired the way
  # config/environments/production.rb wires it.
  describe 'with ActionDispatch::HostAuthorization' do
    let(:inner) { ->(_env) { [200, { 'content-type' => 'text/plain' }, ['ok']] } }

    # Rack::MockRequest does not set the Host header from the URL, so set it
    # the way a real client would.
    def status_for(url, hosts:, forwarded_host: nil)
      uri = URI(url)
      headers = { 'HTTP_HOST' => uri.port == uri.default_port ? uri.host : "#{uri.host}:#{uri.port}" }
      headers['HTTP_X_FORWARDED_HOST'] = forwarded_host if forwarded_host
      app = ActionDispatch::HostAuthorization.new(inner, described_class.parse(hosts),
                                                  exclude: described_class::EXCLUDE)
      app.call(Rack::MockRequest.env_for(url, headers)).first
    end

    let(:hosts) { 'https://www.example.com, example.com, *.herokuapp.com' }

    it 'serves the listed hosts' do
      expect(status_for('https://www.example.com/feed', hosts: hosts)).to eq(200)
      expect(status_for('https://example.com/feed', hosts: hosts)).to eq(200)
      expect(status_for('https://EXAMPLE.com:8443/feed', hosts: hosts)).to eq(200)
    end

    it 'serves subdomains of a leading-dot entry' do
      expect(status_for('https://app-123.herokuapp.com/feed', hosts: hosts)).to eq(200)
    end

    it 'refuses any other host' do
      expect(status_for('https://evil.example/users/password', hosts: hosts)).to eq(403)
      expect(status_for('https://www.example.com.evil.example/feed', hosts: hosts)).to eq(403)
      expect(status_for('https://sub.example.com/feed', hosts: hosts)).to eq(403)
    end

    it 'refuses a forged X-Forwarded-Host on an allowed host' do
      expect(status_for('https://www.example.com/feed', hosts: hosts, forwarded_host: 'evil.example')).to eq(403)
    end

    it 'exempts the health check path, and only that path' do
      expect(status_for('http://10.1.2.3/up', hosts: hosts)).to eq(200)
      expect(status_for('http://10.1.2.3/up/anything', hosts: hosts)).to eq(403)
    end

    it 'checks nothing when ALLOWED_HOSTS is empty' do
      expect(status_for('https://anything.example/feed', hosts: '')).to eq(200)
    end
  end
end
