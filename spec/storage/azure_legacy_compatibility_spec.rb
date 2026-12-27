# frozen_string_literal: true

require 'rails_helper'

# Files uploaded before the adapter swap must stay readable with no migration:
# same container, same blob keys, no prefix. Proven two ways.
#
# 1. "written by the real old adapter": the storage-azurite workflow installs the
#    old stack (Rails 8.0's AzureStorage service on azure-storage-blob 2.0.3, the
#    versions the app ran) from spec/storage/legacy_adapter/Gemfile, has it upload
#    blobs to Azurite (seed.rb), and this spec reads them through the new adapter.
#    The spec then writes blobs of its own, which the old adapter reads back
#    (read_back.rb): the rollback direction.
# 2. "planted over raw REST": a hand-signed `Put Blob`, so the same layout is also
#    checked wherever only Azurite is available.
#
# How the old layout was established: by running that old adapter against Azurite
# and inspecting what it stored. It issues one `Put Blob` per upload to
# <host>/<container>/<key>, where <key> is the Active Storage blob key verbatim,
# as a BlockBlob carrying x-ms-blob-content-type, x-ms-blob-content-md5,
# x-ms-blob-content-disposition and x-ms-meta-* headers. Rails 8.0.5.2's
# azure_storage_service.rb confirms it: `client.create_block_blob(container, key, ...)`
# for uploads and `uri_for(key)` = "<container>/<key>" for URLs.
RSpec.describe 'Blobs stored by the old Azure adapter', :azurite do
  let(:png) { file_fixture('sample.png').binread }

  def md5(bytes)
    Digest::MD5.base64digest(bytes)
  end

  def blob_record(key:, bytes:, content_type:, service:)
    ActiveStorage::Blob.create!(key:, filename: 'old-photo.png', byte_size: bytes.bytesize,
                                checksum: md5(bytes), content_type:, service_name: service.name.to_s)
  end

  context 'when planted over raw REST the way the old adapter uploaded' do
    before(:context) { @service = AzuriteHelper.start('legacy') }

    after(:context) { AzuriteHelper.drop_container(@service) if @service }

    let(:service) { @service }
    let(:key) { SecureRandom.base36(28) }

    def plant(blob_key, bytes, content_type: 'image/png', **)
      AzuriteHelper::RawRest.put_blob(container: service.container, key: blob_key, body: bytes,
                                      content_type:, md5: md5(bytes), **)
    end

    it 'is found and downloaded by the new adapter under the same key' do
      plant(key, png, metadata: { 'origin' => 'legacy' })

      expect(service.exist?(key)).to be(true)
      expect(service.download(key)).to eq(png)
      expect(service.download_chunk(key, 0..7)).to eq(png.byteslice(0, 8))
      properties = service.client.get_blob_properties(key)
      expect([properties.content_type, properties.checksum, properties.metadata])
        .to eq(['image/png', md5(png), { origin: 'legacy' }])
    end

    it 'is served, opened and purged through an existing Active Storage record' do
      plant(key, png)
      plant("variants/#{key}/#{SecureRandom.hex(32)}", png.reverse, content_type: 'image/jpeg')

      AzuriteHelper.with_app_storage(service) do
        blob = blob_record(key:, bytes: png, content_type: 'image/png', service:)

        expect(blob.download).to eq(png)
        blob.open { |file| expect(md5(file.read)).to eq(blob.checksum) }
        response = AzuriteHelper.http_get(blob.url)
        expect([response.code, response['Content-Type']]).to eq(%w[200 image/png])

        blob.purge
        expect(service.client.list_blobs(prefix: key).to_a).to be_empty
        expect(service.client.list_blobs(prefix: "variants/#{key}/").to_a).to be_empty
      end
    end
  end

  context 'when written by the real old adapter (storage-azurite workflow)' do
    manifest_dir = ENV.fetch('LEGACY_AZURE_MANIFEST_DIR', nil)
    manifest_file = manifest_dir && File.join(manifest_dir, 'written_by_old_adapter.json')

    before do
      next if manifest_file && File.exist?(manifest_file)
      raise 'the old adapter did not seed Azurite, and AZURITE_REQUIRED is set' if AzuriteHelper.required?

      # test-off: needs blobs written by the old adapter, which lives in its own bundle |
      # tracking: storage-azurite.yml seeds them and sets AZURITE_REQUIRED, which turns this skip into a failure
      skip 'run spec/storage/legacy_adapter/seed.rb first (see its header) to enable' # rubocop:disable RSpec/Pending -- test-off skip tracked above; AZURITE_REQUIRED turns it into a failure in CI
    end

    let(:manifest) { JSON.parse(File.read(manifest_file), symbolize_names: true) }
    let(:service) { AzuriteHelper.build_service(container: manifest.fetch(:container)) }
    let(:kept) { manifest.fetch(:blobs).reject { |blob| blob[:purge] } }
    let(:originals) { kept.reject { |blob| blob[:key].start_with?('variants/') } }
    let(:purgeable) { manifest.fetch(:blobs).find { |blob| blob[:purge] && !blob[:key].start_with?('variants/') } }

    it 'reads every blob intact under its original key, properties included' do
      kept.each do |legacy|
        body = service.download(legacy[:key])
        properties = service.client.get_blob_properties(legacy[:key])

        expect(md5(body)).to eq(legacy[:checksum]), "#{legacy[:key]} changed"
        expect(body.bytesize).to eq(legacy[:byte_size])
        expect(properties.content_type).to eq(legacy[:content_type])
        expect(properties.checksum).to eq(legacy[:checksum])
        expect(properties.metadata).to eq(legacy[:custom_metadata])
      end
    end

    # The old adapter's own signed URLs cannot be fetched here: against a
    # path-style host such as Azurite's, azure-storage-common 2.0.4 signs the
    # account name into the resource twice and the emulator refuses it (it only
    # ever signed correctly for <account>.blob.core.windows.net). So the old URL
    # is compared for shape, and the new URL is the one actually fetched.
    it 'builds signed URLs for the same location and with the same parameters as the old adapter' do
      originals.each do |legacy|
        new_url = service.url(legacy[:key], expires_in: 5.minutes, filename: ActiveStorage::Filename.new('shown.bin'),
                                            disposition: :inline, content_type: legacy[:content_type])
        old_query = Rack::Utils.parse_query(URI(legacy[:signed_url]).query)
        new_query = Rack::Utils.parse_query(URI(new_url).query)
        response = AzuriteHelper.http_get(new_url)

        expect(URI(new_url).path).to eq(URI(legacy[:signed_url]).path)
        expect(new_query.keys).to match_array(old_query.keys)
        expect(new_query.slice('sp', 'sr', 'rscd', 'rsct')).to eq(old_query.slice('sp', 'sr', 'rscd', 'rsct'))
        expect(response.code).to eq('200')
        expect(md5(response.body)).to eq(legacy[:checksum])
        expect(response['Content-Type']).to eq(legacy[:content_type])
      end
    end

    it 'serves an old blob through its Active Storage record and cleans up old-style variants on purge' do
      legacy = purgeable
      body = service.download(legacy[:key])

      AzuriteHelper.with_app_storage(service) do
        blob = blob_record(key: legacy[:key], bytes: body, content_type: legacy[:content_type], service:)
        expect(blob.download).to eq(body)
        expect(service.client.list_blobs(prefix: "variants/#{legacy[:key]}/").to_a).not_to be_empty

        blob.purge
      end

      expect(service.exist?(legacy[:key])).to be(false)
      expect(service.client.list_blobs(prefix: "variants/#{legacy[:key]}/").to_a).to be_empty
    end

    it 'writes blobs the old adapter can read back, so a rollback needs no data step' do
      blobs = [['rollback0photo0key0abcdefgh12', png, 'image/png'],
               ['rollback0text0key00abcdefgh12', "written by the new adapter\n" * 40, 'text/plain']]
      written = blobs.map do |key, body, content_type|
        service.upload(key, StringIO.new(body), checksum: md5(body), content_type:)
        { key:, checksum: md5(body), content_type: }
      end

      File.write(File.join(manifest_dir, 'written_by_new_adapter.json'),
                 JSON.pretty_generate(container: service.container, blobs: written))
      expect(written.map { |blob| service.exist?(blob[:key]) }).to all(be(true))
    end
  end
end
