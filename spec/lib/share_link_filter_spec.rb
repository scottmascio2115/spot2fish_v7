# frozen_string_literal: true

require 'rails_helper'

# The one filter that takes a shared catch token out of text. The JSON log and
# the Sentry hooks both call it; their own specs show where.
RSpec.describe ShareLinkFilter do
  let(:mark) { '[gone]' }
  let(:token) { CatchShare.token_for(create(:catch, :public, spot: nil)) }

  describe '.text' do
    it 'replaces what follows /c/, and the token by its own shape anywhere else', :aggregate_failures do
      encoded = token.sub('--', '%2D%2d')
      { "GET /c/#{token}/photo?a=1 200" => 'GET /c/[gone]?a=1 200', "/c/#{encoded}#top" => '/c/[gone]#top',
        "%2Fc%2F#{token}" => '%2Fc%2F[gone]', "/#{token}/more" => '/[gone]/more',
        "/c%252F#{encoded} twice /%63/#{token}" => '/[gone] twice /%63/[gone]',
        "\"#{token}\"," => '[gone]' }.each do |text, filtered|
        expect(described_class.text(text, mark)).to eq(filtered)
      end
    end

    it 'leaves text with neither alone', :aggregate_failures do
      ['', 'plain text', '/catches/12?type=c', '/c/', '/blog/one--two', "/tok--#{'a1' * 31}b",
       "café\napp/models/spot.rb:12"].each do |text|
        expect(described_class.text(text, mark)).to eq(text)
      end
    end

    it 'does not change the string it is given' do
      text = "/c/#{token}".freeze

      expect(described_class.text(text, mark)).to eq('/c/[gone]')
      expect(text).to eq("/c/#{token}")
    end
  end

  describe '.deep' do
    it 'filters the strings inside hashes and arrays and returns other values as they are' do
      page = URI("http://www.example.com/c/#{token}")
      value = { path: "/#{token}", 'list' => [1, "/c/#{token}", { at: [token, nil] }], status: 200, ok: true, page: }

      expect(described_class.deep(value, mark))
        .to eq(path: '/[gone]', 'list' => [1, '/c/[gone]', { at: ['[gone]', nil] }], status: 200, ok: true, page:)
    end

    it 'filters what its block makes of a value that is not a string, hash or array' do
      page = URI("http://www.example.com/c/#{token}")

      expect(described_class.deep({ list: [page, 3] }, mark) { |other| other.is_a?(URI) ? other.to_s : other })
        .to eq(list: ['http://www.example.com/c/[gone]', 3])
    end

    it 'takes a value nested as deep as JSON allows, and returns the mark for one that never ends' do
      deepest = (1..100).reduce("/c/#{token}") { |inner, _| [inner] }
      endless = { path: "/c/#{token}" }
      endless[:one] = endless
      endless[:two] = [endless]

      expect(described_class.deep(deepest, mark).flatten).to eq(['/c/[gone]'])
      expect(described_class.deep(endless, mark)).to eq(mark)
    end
  end

  it 'never raises and never returns text it could not check', :aggregate_failures do
    address = "/c/#{token}"

    expect(described_class.text("caf\xE9 #{address}", mark)).to eq("caf\uFFFD /c/[gone]")
    expect(described_class.text("/c/\xFF#{token}", mark)).to eq('/c/[gone]')
    expect(described_class.text("caf\xE9 #{address}".b, mark)).to eq("caf\xE9 /c/[gone]".b)
    %w[UTF-16LE UTF-16BE UTF-16 UTF-32LE].each do |encoding|
      expect(described_class.text(address.encode(encoding), mark)).to eq(mark), encoding
      expect(described_class.deep({ to: [address.encode(encoding)] }, mark)).to eq(to: [mark]), encoding
    end
    expect(described_class.text(nil, mark)).to eq(mark)
    expect(described_class.deep([Object.new], mark) { raise address }).to eq(mark)
  end
end
