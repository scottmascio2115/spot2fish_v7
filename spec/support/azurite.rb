# frozen_string_literal: true

require 'net/http'
require 'openssl'
require 'base64'
require 'time'

# Runs storage specs against Azurite, Microsoft's Azure Storage emulator, through
# the real ActiveStorage::Service::AzureBlobService (the production adapter).
#
# Tag a group with `:azurite`. Locally the group is skipped when no emulator is
# listening; in CI (.github/workflows/storage-azurite.yml sets AZURITE_REQUIRED)
# an unreachable emulator FAILS the group instead, so a broken service container
# can never turn these specs into a silent green.
#
# Start one locally with either of:
#   docker run --rm -p 10000:10000 mcr.microsoft.com/azure-storage/azurite:3.38.0
#   npx azurite-blob --inMemoryPersistence
#
# Nothing here can reach a real Azure account: every service is built from the
# emulator's endpoint and its fixed development account, never from credentials.
module AzuriteHelper
  # Azurite's built-in development account. Both values are public constants
  # printed in Microsoft's documentation and accepted by every Azurite install;
  # they open nothing but a local emulator.
  ACCOUNT_NAME = 'devstoreaccount1'
  ACCOUNT_KEY =
    'Eby8vdM02xNOcqFlqUwJPLlmEtlCDXJ1OUzFT50uSRZ6IFsuFq2UVErCz4I6tq/K1SZFPTOtr/KBHBeksoGMGw==' # gitleaks:allow

  module_function

  def endpoint
    ENV.fetch('AZURITE_BLOB_ENDPOINT', "http://127.0.0.1:10000/#{ACCOUNT_NAME}")
  end

  def required?
    ENV['AZURITE_REQUIRED'].present?
  end

  # True only when the endpoint answers like Azurite does; an open port that
  # belongs to something else does not count.
  def reachable?
    return @reachable if defined?(@reachable)

    @reachable = begin
      http_get("#{endpoint}?comp=list")['Server'].to_s.include?('Azurite')
    rescue StandardError
      false
    end
  end

  def service_config(container:, **overrides)
    { service: 'AzureBlob', storage_account_name: ACCOUNT_NAME, storage_access_key: ACCOUNT_KEY,
      container: container, storage_blob_host: endpoint }.merge(overrides)
  end

  # A real AzureBlobService. `name:` matters when blobs are created through
  # Active Storage models, which record it as `service_name`.
  def build_service(container:, name: :microsoft, **overrides)
    ActiveStorage::Service.configure(name, { name.to_s => service_config(container: container, **overrides) })
  end

  def unique_container(label)
    "spec-#{label}-#{SecureRandom.hex(6)}"
  end

  def create_container(service)
    service.client.create_container
  end

  # For `before(:context)`: a service on a fresh container of its own, or nil
  # when the emulator is unreachable (the :azurite hook below has then already
  # skipped or failed the group).
  def start(label)
    return unless reachable?

    build_service(container: unique_container(label)).tap { |service| create_container(service) }
  end

  def drop_container(service)
    service.client.delete_container
  rescue StandardError
    nil
  end

  def http_get(url, headers = {})
    uri = URI(url)
    Net::HTTP.start(uri.host, uri.port, open_timeout: 3, read_timeout: 30) do |http|
      http.get(uri.request_uri, headers)
    end
  end

  # Makes `service` the app's storage for the duration of the block, the way
  # production.rb's `config.active_storage.service = :microsoft` does: new blobs
  # record `service_name: "microsoft"` and are found again through the registry.
  def with_app_storage(service)
    original_service = ActiveStorage::Blob.service
    original_registry = ActiveStorage::Blob.services
    ActiveStorage::Blob.services = SingleServiceRegistry.new(service)
    ActiveStorage::Blob.service = service
    yield
  ensure
    ActiveStorage::Blob.service = original_service
    ActiveStorage::Blob.services = original_registry
  end

  # Stands in for ActiveStorage::Service::Registry with exactly one service, so
  # no lookup can fall through to config/storage.yml (and real credentials).
  class SingleServiceRegistry
    def initialize(service)
      @service = service
    end

    def fetch(name)
      return @service if name.to_s == @service.name.to_s

      block_given? ? yield(name) : raise(KeyError, "no storage service named #{name} in this spec")
    end
  end

  # A hand-rolled Shared Key client that shares no code with either adapter. It
  # issues the single `Put Blob` request the old adapter (azure-storage-blob
  # 2.0.3 behind Rails 8.0's AzureStorage service) sent for an upload, so specs
  # can plant "old" blobs without that gem installed.
  module RawRest
    API_VERSION = '2018-11-09' # the version azure-storage-blob 2.0.3 spoke

    module_function

    # `properties`: content_type:, md5:, and optionally content_disposition:.
    def put_blob(container:, key:, body:, metadata: {}, **properties)
      uri = URI("#{AzuriteHelper.endpoint}/#{container}/#{key}")
      request = Net::HTTP::Put.new(uri, signed_headers(uri, body, metadata, properties))
      request.body = body
      response = Net::HTTP.start(uri.host, uri.port) { |http| http.request(request) }
      raise "raw Put Blob failed: #{response.code} #{response.body}" unless response.code == '201'

      response
    end

    def signed_headers(uri, body, metadata, properties)
      headers = blob_headers(body, properties).merge(metadata.transform_keys { |name| "x-ms-meta-#{name}" })
      headers.merge('Authorization' => authorization('PUT', uri, headers))
    end

    def blob_headers(body, properties)
      { 'x-ms-blob-type' => 'BlockBlob', 'x-ms-blob-content-type' => properties.fetch(:content_type),
        'x-ms-blob-content-md5' => properties.fetch(:md5),
        'x-ms-blob-content-disposition' => properties[:content_disposition],
        'x-ms-date' => Time.now.httpdate, 'x-ms-version' => API_VERSION,
        'Content-Length' => body.bytesize.to_s, 'Content-Type' => 'application/octet-stream' }.compact
    end

    def authorization(verb, uri, headers)
      ms_headers = headers.select { |name, _| name.start_with?('x-ms-') }
                          .sort.map { |name, value| "#{name}:#{value}" }.join("\n")
      string_to_sign = [verb, '', '', headers['Content-Length'], '', headers['Content-Type'], '', '', '', '', '', '',
                        ms_headers, "/#{AzuriteHelper::ACCOUNT_NAME}#{uri.path}"].join("\n")
      signature = OpenSSL::HMAC.digest('sha256', Base64.decode64(AzuriteHelper::ACCOUNT_KEY), string_to_sign)
      "SharedKey #{AzuriteHelper::ACCOUNT_NAME}:#{Base64.strict_encode64(signature)}"
    end
  end
end

RSpec.configure do |config|
  config.before(:context, :azurite) do
    next if AzuriteHelper.reachable?

    message = "Azurite is not reachable at #{AzuriteHelper.endpoint}"
    raise "#{message}, and AZURITE_REQUIRED is set: refusing to skip the storage specs" if AzuriteHelper.required?

    # test-off: the storage specs need an Azurite emulator, which the main RSpec legs do not start |
    # tracking: storage-azurite.yml runs them against one with AZURITE_REQUIRED set (skip becomes failure)
    skip "#{message} (see spec/support/azurite.rb to start one)"
  end
end
