# frozen_string_literal: true

# The rollback direction: reads, with the OLD adapter, the blobs that the NEW
# adapter's spec wrote (manifest written_by_new_adapter.json). Exits non-zero on
# any mismatch, so reverting the adapter swap is proven to need no data step.
#
#   BUNDLE_GEMFILE=spec/storage/legacy_adapter/Gemfile bundle exec ruby spec/storage/legacy_adapter/read_back.rb
require_relative 'legacy_service'

manifest = JSON.parse(File.read(LegacyAzure.manifest_path('written_by_new_adapter.json')))
service = LegacyAzure.service
failures = []

manifest.fetch('blobs').each do |blob|
  key = blob.fetch('key')
  failures << "#{key}: missing" unless service.exist?(key)
  body = service.download(key)
  failures << "#{key}: checksum differs" unless Digest::MD5.base64digest(body) == blob.fetch('checksum')

  properties = service.client.get_blob_properties(LegacyAzure.container, key).properties
  unless properties[:content_type] == blob.fetch('content_type')
    failures << "#{key}: content type #{properties[:content_type]}"
  end
  failures << "#{key}: stored checksum differs" unless properties[:content_md5] == blob.fetch('checksum')
rescue StandardError => e
  failures << "#{key}: #{e.class} #{e.message}"
end

abort("Old adapter could not read what the new adapter wrote:\n#{failures.join("\n")}") if failures.any?
puts "Old adapter read all #{manifest.fetch('blobs').size} blobs written by the new adapter"
