# frozen_string_literal: true

require 'securerandom'
require 'digest'
require 'stringio'
require 'net/http'
require 'timeout'

# Deploy-time proof that the configured Active Storage service really works,
# run by `rake storage:verify` in the release phase (see Procfile) before the
# new code takes traffic.
#
# Why it exists: with the Azure adapter, signing a URL is pure arithmetic. A
# wrong key, account or container never raises while a page renders; it just
# produces links that Azure answers with 403/404, i.e. every photo in the app
# silently turns into a broken image. Uploads fail loudly, but only when the
# first angler tries one. This check moves both failures to the release phase,
# where a failure aborts the release and the previous version keeps serving.
#
# It only acts on the Azure service. It writes one small probe blob under
# `healthcheck/`, deletes it again, and otherwise only reads.
module StorageVerifier
  class Failure < StandardError; end

  PROBE_PREFIX = 'healthcheck/'
  # How many of the newest stored files to look for in the container.
  SAMPLE_SIZE = 10
  # A file larger than this is checked for existence only, never downloaded.
  MAX_VERIFIED_DOWNLOAD = 20.megabytes
  # Uploads in flight are skipped: their blob row can exist before the file does.
  SETTLE_TIME = 1.hour
  TIMEOUT = 90
  HTTP_TIMEOUT = 15

  module_function

  # @return [Array<String>] one human-readable line per check that passed, or
  #   [] when the service is not Azure (nothing to verify).
  # @raise [Failure] with a message that says what to look at.
  def run(service: ActiveStorage::Blob.service)
    return [] unless azure?(service)

    Timeout.timeout(TIMEOUT) do
      [round_trip(service), existing_files(service)].flatten.compact
    end
  rescue Timeout::Error
    raise Failure, "storage did not answer within #{TIMEOUT}s (container #{service.container})"
  end

  def azure?(service)
    # By name: the adapter gem is only loaded where a service uses it.
    service.class.name.to_s.end_with?('::AzureBlobService')
  end

  # Upload, read back, fetch through a signed URL the way a browser does, delete.
  def round_trip(service)
    key = "#{PROBE_PREFIX}#{SecureRandom.uuid}"
    data = "storage-verify-#{SecureRandom.hex(8)}"
    explain(service) do
      service.upload(key, StringIO.new(data), checksum: Digest::MD5.base64digest(data), content_type: 'text/plain')
      raise Failure, 'the probe file read back different bytes than were written' unless service.download(key) == data

      signed_url_check(service, key, data)
    end
    "upload, download and signed URL round trip OK (container #{service.container})"
  ensure
    quietly { service.delete(key) } if key
  end

  def signed_url_check(service, key, data)
    url = service.url(key, expires_in: 5.minutes, filename: ActiveStorage::Filename.new('probe.txt'),
                           disposition: :inline, content_type: 'text/plain')
    response = http_get(url)
    return if response.code == '200' && response.body == data

    raise Failure, "a signed URL was refused with HTTP #{response.code}: every image link the app renders would " \
                   'be broken. Check the storage access key and the account network rules'
  end

  # Files written by earlier releases must still be where this release looks
  # for them: same container, same key layout. Read-only.
  def existing_files(service)
    blobs = recent_blobs(service)
    return 'no stored files yet, nothing older to check' if blobs.empty?

    found = explain(service) { blobs.select { |blob| service.exist?(blob.key) } }
    if found.empty?
      raise Failure, "none of the #{blobs.size} most recent stored files exist in container " \
                     "#{service.container}: wrong container, account or key layout"
    end

    [found_line(service, blobs, found), checksum_line(service, found)]
  end

  def found_line(service, blobs, found)
    "#{found.size} of the #{blobs.size} most recent stored files found in container #{service.container}"
  end

  def checksum_line(service, found)
    blob = found.select { |candidate| candidate.byte_size <= MAX_VERIFIED_DOWNLOAD }.min_by(&:byte_size)
    return if blob.nil?

    bytes = explain(service) { service.download(blob.key) }
    unless Digest::MD5.base64digest(bytes) == blob.checksum
      raise Failure, "stored file #{blob.key} downloaded with a checksum that does not match its record"
    end

    "an existing stored file downloaded intact (#{blob.byte_size} bytes)"
  end

  def recent_blobs(service)
    ActiveStorage::Blob.where(service_name: service.name.to_s)
                       .where(created_at: ..SETTLE_TIME.ago)
                       .order(id: :desc).limit(SAMPLE_SIZE).to_a
  rescue ActiveRecord::StatementInvalid, ActiveRecord::NoDatabaseError
    # First release of a brand-new database: the tables arrive with db:migrate.
    []
  end

  def http_get(url)
    uri = URI(url)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                                        open_timeout: HTTP_TIMEOUT, read_timeout: HTTP_TIMEOUT) do |http|
      http.get(uri.request_uri)
    end
  end

  # Turns the adapter's and the network's errors into one Failure that names the
  # likely cause, instead of a bare status code in a stack trace.
  def explain(service)
    yield
  rescue Failure
    raise
  rescue StandardError => e
    raise Failure, "#{e.class}: #{e.message.to_s[0, 200]} (container #{service.container}). #{hint_for(e)}"
  end

  def hint_for(error)
    case error.class.name
    when 'AzureBlob::Http::ForbiddenError'
      'The access key or account name is wrong, or a firewall blocks this host.'
    when 'AzureBlob::Http::FileNotFoundError', 'ActiveStorage::FileNotFoundError'
      'The container does not exist in this storage account.'
    when 'ActiveStorage::IntegrityError' then 'The upload was corrupted in transit.'
    else 'The storage account could not be reached.'
    end
  end

  def quietly
    yield
  rescue StandardError
    nil
  end
end
