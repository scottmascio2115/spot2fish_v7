# frozen_string_literal: true

# Writes blobs into Azurite with the OLD adapter, the way the app did before the
# switch, and records what it wrote in a manifest. The new adapter's spec
# (spec/storage/azure_legacy_compatibility_spec.rb) then reads every one of them.
#
#   BUNDLE_GEMFILE=spec/storage/legacy_adapter/Gemfile bundle exec ruby spec/storage/legacy_adapter/seed.rb
require_relative 'legacy_service'

service = LegacyAzure.service
begin
  service.client.create_container(LegacyAzure.container)
rescue Azure::Core::Http::HTTPError => e
  raise unless e.status_code == 409
end

# Keys shaped like the ones Active Storage generates (28 base36 characters), and
# the legacy untracked-variant layout `variants/<blob key>/<digest>`.
png = File.binread(File.expand_path('../../fixtures/files/sample.png', __dir__))
text = "written by the old adapter\n" * 50
photo = 'legacy0photo0key0abcdefghi12'
purged = 'legacy0purge0key0abcdefghi12'
entries = [
  { key: photo, body: png, content_type: 'image/png', custom_metadata: {} },
  { key: 'legacy0text0key00abcdefghi12', body: text, content_type: 'text/plain',
    filename: 'old notes.txt', disposition: 'attachment', custom_metadata: { 'origin' => 'legacy' } },
  { key: "variants/#{photo}/#{Digest::SHA256.hexdigest('variation')}", body: png.reverse,
    content_type: 'image/jpeg', custom_metadata: {} },
  # A pair the spec purges, kept apart so the read checks never race it.
  { key: purged, body: png, content_type: 'image/png', custom_metadata: {}, purge: true },
  { key: "variants/#{purged}/#{Digest::SHA256.hexdigest('variation')}", body: png.reverse,
    content_type: 'image/jpeg', custom_metadata: {}, purge: true }
]

manifest = entries.map do |entry|
  checksum = Digest::MD5.base64digest(entry[:body])
  # Same call ActiveStorage::Blob#upload makes: service.upload(key, io, checksum:, **service_metadata).
  service.upload(entry[:key], StringIO.new(entry[:body]), checksum: checksum, content_type: entry[:content_type],
                                                          filename: entry[:filename] && ActiveStorage::Filename.new(entry[:filename]),
                                                          disposition: entry[:disposition],
                                                          custom_metadata: entry[:custom_metadata])
  signed_url = service.url(entry[:key], expires_in: 3600, filename: ActiveStorage::Filename.new('shown.bin'),
                                        disposition: :inline, content_type: entry[:content_type])
  entry.except(:body).merge(checksum: checksum, byte_size: entry[:body].bytesize, signed_url: signed_url)
end

File.write(LegacyAzure.manifest_path('written_by_old_adapter.json'),
           JSON.pretty_generate(container: LegacyAzure.container, blobs: manifest))
puts "Old adapter wrote #{manifest.size} blobs to #{LegacyAzure.container}"
