# frozen_string_literal: true

require 'rails_helper'

# The production storage adapter (azure-blob's AzureBlob service) exercised for
# real against the Azurite emulator: every Active Storage service call the app
# makes, the URLs it hands to browsers, and how failures surface.
RSpec.describe 'AzureBlob storage service against Azurite', :azurite do
  before(:context) { @service = AzuriteHelper.start('service') }

  after(:context) { AzuriteHelper.drop_container(@service) if @service }

  let(:service) { @service }
  let(:key) { SecureRandom.base36(28) }
  let(:data) { SecureRandom.random_bytes(2048) }
  let(:filename) { ActiveStorage::Filename.new('big bass.png') }

  def md5(bytes)
    Digest::MD5.base64digest(bytes)
  end

  def upload(upload_key = key, bytes = data, **)
    service.upload(upload_key, StringIO.new(bytes), checksum: md5(bytes), **)
  end

  def properties(blob_key = key)
    service.client.get_blob_properties(blob_key)
  end

  def signed_url(blob_key = key, expires_in: 5.minutes, disposition: :inline, content_type: 'image/png')
    service.url(blob_key, expires_in:, filename:, disposition:, content_type:)
  end

  describe 'upload and download' do
    it 'stores the bytes under exactly <container>/<key> and reads them back as binary' do
      upload

      downloaded = service.download(key)
      expect(downloaded).to eq(data)
      expect(downloaded.encoding).to eq(Encoding::BINARY)
      expect(service.client.list_blobs(prefix: key).to_a).to eq([key])
    end

    # StoredPhotoLocationScrub (rake photos:scrub_locations) writes a scrubbed
    # photo back under the key it already has.
    it 'replaces the bytes and checksum of an existing key when it is uploaded again' do
      upload(key, data, content_type: 'image/jpeg')
      replacement = SecureRandom.random_bytes(data.bytesize)

      upload(key, replacement, content_type: 'image/jpeg')

      expect(service.download(key)).to eq(replacement)
      expect(properties.checksum).to eq(md5(replacement))
      expect(properties.content_type).to eq('image/jpeg')
      expect(service.client.list_blobs(prefix: key).to_a).to eq([key])
    end

    it 'has Azure verify the MD5 checksum and raises ActiveStorage::IntegrityError on a mismatch' do
      expect { service.upload(key, StringIO.new(data), checksum: md5('something else')) }
        .to raise_error(ActiveStorage::IntegrityError)
      expect(service.exist?(key)).to be(false)
    end

    it 'records the checksum, content type, disposition and custom metadata on the blob' do
      upload(key, data, content_type: 'image/png', filename:, disposition: :attachment,
                        custom_metadata: { 'origin' => 'spec' })

      blob = properties
      expect(blob.checksum).to eq(md5(data))
      expect(blob.content_type).to eq('image/png')
      expect(blob.content_disposition).to start_with('attachment; filename="big bass.png"')
      expect(blob.metadata).to eq(origin: 'spec')
      expect(blob.size).to eq(data.bytesize)
    end

    it 'accepts a Tempfile, which is what a form upload hands the service' do
      Tempfile.create('upload') do |file|
        file.binmode
        file.write(data)
        file.rewind
        service.upload(key, file, checksum: md5(data))
      end

      expect(service.download(key)).to eq(data)
    end

    it 'streams a download in chunks without loading the file whole' do
      big = SecureRandom.random_bytes(11.megabytes)
      upload(key, big)

      chunks = []
      service.download(key) { |chunk| chunks << chunk }

      # The adapter reads 5 MB ranges: 11 MB arrives as 5 + 5 + 1.
      expect(chunks.map(&:bytesize)).to eq([5.megabytes, 5.megabytes, 1.megabyte])
      expect(md5(chunks.join)).to eq(md5(big))
    end

    it 'downloads byte ranges, inclusive and exclusive (used when analysing a file)' do
      upload(key, 'abcdefghij')

      expect(service.download_chunk(key, 0..3)).to eq('abcd')
      expect(service.download_chunk(key, 2...5)).to eq('cde')
    end
  end

  describe 'large files' do
    it 'keeps single-request uploads (the checksum-verified path) for anything under 128 MB' do
      expect(AzureBlob::DEFAULT_BLOCK_SIZE).to eq(128.megabytes)
    end

    it 'splits a file above the block threshold into blocks and commits them intact' do
      stub_const('AzureBlob::DEFAULT_BLOCK_SIZE', 1.megabyte)
      big = SecureRandom.random_bytes(3.megabytes + 512.kilobytes)

      upload(key, big, content_type: 'video/mp4')

      expect(md5(service.download(key))).to eq(md5(big))
      expect(properties.size).to eq(big.bytesize)
      expect(properties.content_type).to eq('video/mp4')
      expect(properties.checksum).to eq(md5(big))
    end
  end

  describe 'exist?, delete and delete_prefixed' do
    it 'reports existence' do
      expect(service.exist?(key)).to be(false)
      upload
      expect(service.exist?(key)).to be(true)
    end

    it 'deletes a blob and tolerates deleting it twice' do
      upload
      service.delete(key)

      expect(service.exist?(key)).to be(false)
      expect { service.delete(key) }.not_to raise_error
    end

    it 'deletes every blob under a prefix and nothing else (variant cleanup on purge)' do
      upload("variants/#{key}/one")
      upload("variants/#{key}/two")
      upload("variants/#{key}zzz/other-blob")
      upload

      service.delete_prefixed("variants/#{key}/")

      expect(service.exist?("variants/#{key}/one")).to be(false)
      expect(service.exist?("variants/#{key}/two")).to be(false)
      expect(service.exist?("variants/#{key}zzz/other-blob")).to be(true)
      expect(service.exist?(key)).to be(true)
    end
  end

  describe 'compose' do
    it 'concatenates blobs into a new one' do
      upload("#{key}-a", 'first ')
      upload("#{key}-b", 'second')

      service.compose(["#{key}-a", "#{key}-b"], "#{key}-joined", content_type: 'text/plain')

      expect(service.download("#{key}-joined")).to eq('first second')
    end
  end

  describe 'signed URLs (how every image reaches a browser)' do
    before { upload(key, data, content_type: 'application/octet-stream') }

    it 'is private: the container refuses an unsigned request' do
      expect(service).not_to be_public
      expect(AzuriteHelper.http_get("#{AzuriteHelper.endpoint}/#{service.container}/#{key}").code).not_to eq('200')
    end

    it 'serves the blob with the requested content type and disposition' do
      response = AzuriteHelper.http_get(signed_url)

      expect(response.code).to eq('200')
      expect(response.body.b).to eq(data)
      expect(response['Content-Type']).to eq('image/png')
      expect(response['Content-Disposition']).to eq(%(inline; filename="big bass.png"; filename*=UTF-8''big%20bass.png))
    end

    it 'points at <host>/<container>/<key> with a read-only token that expires when asked' do
      uri = URI(signed_url(expires_in: 5.minutes))
      query = Rack::Utils.parse_query(uri.query)

      expect(uri.to_s).to start_with("#{AzuriteHelper.endpoint}/#{service.container}/#{key}?")
      expect(query['sp']).to eq('r')
      expect(query['sr']).to eq('b')
      expect(Time.iso8601(query['se'])).to be_within(10.seconds).of(5.minutes.from_now)
    end

    it 'is refused once expired' do
      expect(AzuriteHelper.http_get(signed_url(expires_in: -1.minute)).code).to eq('403')
    end

    it 'is refused when the signature or the key in the path is tampered with' do
      other = SecureRandom.base36(28)
      upload(other)
      url = signed_url

      expect(AzuriteHelper.http_get(url.sub(/sig=[^&]{4}/, 'sig=AAAA')).code).to eq('403')
      expect(AzuriteHelper.http_get(url.sub(key, other)).code).to eq('403')
    end

    it 'cannot be used to overwrite or delete the blob' do
      uri = URI(signed_url)
      put = Net::HTTP::Put.new(uri, 'x-ms-blob-type' => 'BlockBlob')
      put.body = 'defaced'
      responses = Net::HTTP.start(uri.host, uri.port) { |http| [http.request(put), http.delete(uri.request_uri)] }

      expect(responses.map(&:code)).to all(eq('403'))
      expect(service.download(key)).to eq(data)
    end
  end

  describe 'direct uploads (the app keeps its endpoint closed, see spec/requests/direct_uploads_spec.rb)' do
    it 'still produces a working upload URL and headers at the service level' do
      url = service.url_for_direct_upload(key, expires_in: 5.minutes, content_type: 'image/png',
                                               content_length: data.bytesize, checksum: md5(data))
      headers = service.headers_for_direct_upload(key, content_type: 'image/png', checksum: md5(data))
      uri = URI(url)
      request = Net::HTTP::Put.new(uri, headers.compact)
      request.body = data

      expect(Net::HTTP.start(uri.host, uri.port) { |http| http.request(request) }.code).to eq('201')
      expect(service.download(key)).to eq(data)
    end
  end

  describe 'errors' do
    it 'raises ActiveStorage::FileNotFoundError for a missing blob on every read path' do
      expect { service.download(key) }.to raise_error(ActiveStorage::FileNotFoundError)
      expect { service.download(key) { |chunk| chunk } }.to raise_error(ActiveStorage::FileNotFoundError)
      expect { service.download_chunk(key, 0..10) }.to raise_error(ActiveStorage::FileNotFoundError)
    end

    it 'fails loudly on upload and download when the access key is wrong' do
      wrong_key = Base64.strict_encode64(SecureRandom.random_bytes(64))
      impostor = AzuriteHelper.build_service(container: service.container, storage_access_key: wrong_key)
      upload

      expect { impostor.upload(SecureRandom.base36(28), StringIO.new(data), checksum: md5(data)) }
        .to raise_error(AzureBlob::Http::ForbiddenError)
      expect { impostor.download(key) }.to raise_error(AzureBlob::Http::ForbiddenError)
    end

    it 'signs URLs without complaint with a wrong key, and Azure then refuses them' do
      # The silent failure mode StorageVerifier exists for: rendering a page never
      # contacts Azure, so a bad key only shows up as broken images.
      wrong_key = Base64.strict_encode64(SecureRandom.random_bytes(64))
      impostor = AzuriteHelper.build_service(container: service.container, storage_access_key: wrong_key)
      upload

      url = impostor.url(key, expires_in: 5.minutes, filename:, disposition: :inline, content_type: 'image/png')

      expect(AzuriteHelper.http_get(url).code).to eq('403')
    end

    it 'fails loudly on upload when the container does not exist' do
      nowhere = AzuriteHelper.build_service(container: AzuriteHelper.unique_container('missing'))

      expect { nowhere.upload(key, StringIO.new(data), checksum: md5(data)) }
        .to raise_error(ActiveStorage::FileNotFoundError)
      expect(nowhere.exist?(key)).to be(false)
    end

    it 'refuses to build a service with no access key, so a misconfigured app cannot boot' do
      expect { AzuriteHelper.build_service(container: 'any', storage_access_key: '') }
        .to raise_error(AzureBlob::Error, /access_key/)
    end
  end

  describe 'connection failures' do
    # A server that accepts connections and hangs up without answering.
    def with_dead_server
      server = TCPServer.new('127.0.0.1', 0)
      connections = 0
      thread = Thread.new { loop { server.accept.close.then { connections += 1 } } }
      thread.report_on_exception = false
      yield "http://127.0.0.1:#{server.addr[1]}/#{AzuriteHelper::ACCOUNT_NAME}", -> { connections }
    ensure
      server&.close
      thread&.kill
    end

    it 'raises instead of hanging or swallowing the error, after at most one automatic retry' do
      with_dead_server do |host, connections|
        dead = AzuriteHelper.build_service(container: 'any', storage_blob_host: host)

        expect { dead.download(key) }.to raise_error(StandardError)
        expect { dead.upload(key, StringIO.new(data), checksum: md5(data)) }.to raise_error(StandardError)
        expect(connections.call).to be_between(2, 4)
      end
    end

    it 'raises a connection error straight away when nothing is listening' do
      server = TCPServer.new('127.0.0.1', 0)
      port = server.addr[1]
      server.close
      unreachable = AzuriteHelper.build_service(container: 'any',
                                                storage_blob_host: "http://127.0.0.1:#{port}/devstoreaccount1")

      expect { unreachable.exist?(key) }.to raise_error(SystemCallError)
    end

    it 'gives every request the Net::HTTP default limits (60 s to connect, 60 s to read)' do
      seen = nil
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        seen = original.call(*args)
      end

      service.exist?(key)

      expect([seen.open_timeout, seen.read_timeout, seen.max_retries]).to eq([60, 60, 1])
    end
  end
end
