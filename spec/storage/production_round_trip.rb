# frozen_string_literal: true

# Production-mode storage check for the storage-azurite workflow. Run with
#
#   RAILS_ENV=production AZURE_STORAGE_BLOB_HOST=<azurite endpoint> ... \
#     bundle exec rails runner spec/storage/production_round_trip.rb
#
# It boots the app exactly as a deploy does (production.rb, the real `microsoft`
# entry of config/storage.yml, the mini_magick variant processor) and drives
# Active Storage end to end against the Azurite emulator. RSpec cannot cover
# this: the test environment stores files on disk and loads different gems.
#
# It refuses to run against anything but the emulator named in
# AZURE_STORAGE_BLOB_HOST, so it can never write to a real storage account.
require 'net/http'

def check(label)
  result = yield
  abort("FAILED: #{label}") unless result
  puts "ok: #{label}"
end

service = ActiveStorage::Blob.service
emulator = ENV.fetch('AZURE_STORAGE_BLOB_HOST')
target = service.respond_to?(:client) ? service.client.generate_uri('probe').to_s : service.class.name
unless Rails.env.production? && target.start_with?("#{emulator}/") && !target.include?('core.windows.net')
  abort("Refusing to run: expected production mode against #{emulator}, got #{Rails.env} against #{target}")
end

check('production uses the azure-blob adapter under the name existing blob rows carry') do
  service.instance_of?(ActiveStorage::Service::AzureBlobService) && service.name == :microsoft
end
check('production transcodes with mini_magick') { ActiveStorage.variant_processor == :mini_magick }
check('the old adapter is not loaded') { !defined?(Azure::Storage) }

service.client.create_container unless service.client.container_exist?

fetch = lambda do |url|
  uri = URI(url)
  Net::HTTP.start(uri.host, uri.port, open_timeout: 5, read_timeout: 30) { |http| http.get(uri.request_uri) }
end

png = Rails.root.join('spec/fixtures/files/sample.png').binread
blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(png), filename: 'sample.png', content_type: 'image/png')
check('upload stores the file under its blob key') { service.exist?(blob.key) && blob.service_name == 'microsoft' }
check('download returns the same bytes') { blob.download == png }
check('the signed URL serves the file with its content type') do
  response = fetch.call(blob.url)
  response.code == '200' && response.body.b == png && response['Content-Type'] == 'image/png'
end
check('the signed URL expires in five minutes, the Active Storage default') do
  expiry = Time.iso8601(Rack::Utils.parse_query(URI(blob.url).query).fetch('se'))
  (expiry - 5.minutes.from_now).abs < 15
end
check('an unsigned request is refused') { fetch.call(blob.url.split('?').first).code != '200' }

heic = Rails.root.join('spec/fixtures/files/sample.heic').binread
photo = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(heic), filename: 'IMG_0001.HEIC',
                                               content_type: 'image/heic')
variant = photo.variant(format: :jpg, resize_to_limit: [1600, 1600]).processed
variant_key = variant.key
check('a HEIC photo is transcoded to a JPEG variant stored in the container') do
  response = fetch.call(variant.url)
  service.exist?(variant_key) && response.code == '200' && response['Content-Type'] == 'image/jpeg' &&
    response.body.b.start_with?("\xFF\xD8\xFF".b)
end

blob.purge
photo.purge
# Purging a photo hands its variants to ActiveStorage::PurgeJob. In production
# that job is stored in Solid Queue and run by the supervisor inside Puma
# (proven by the queue-in-puma workflow); no Puma runs here, so execute what
# was enqueued, exactly as a worker would.
if ActiveJob::Base.queue_adapter_name == 'solid_queue'
  SolidQueue::Job.where(finished_at: nil).order(:id).each { |job| ActiveJob::Base.execute(job.arguments) }
end
check('purge deletes the originals and the variant from the container') do
  [blob.key, photo.key, variant_key].none? { |key| service.exist?(key) }
end

puts 'Production-mode storage round trip passed'
