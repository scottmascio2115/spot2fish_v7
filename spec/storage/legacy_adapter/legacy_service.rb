# frozen_string_literal: true

# Loads Rails 8.0's built-in Azure service outside a Rails app and builds one
# pointed at the Azurite emulator. Shared by seed.rb and read_back.rb.
require 'bundler/setup'
require 'openssl'
require 'json'
require 'digest'
require 'stringio'
require 'active_support/all'
require 'action_dispatch'
require 'active_storage'
require 'active_storage/service'
require File.join(Gem.loaded_specs.fetch('activestorage').full_gem_path, 'app/models/active_storage/filename')
# The service announces its own removal on load; that is the point of this bundle.
ActiveStorage.deprecator.silence { require 'active_storage/service/azure_storage_service' }

module LegacyAzure
  module_function

  def container
    ENV.fetch('LEGACY_AZURE_CONTAINER')
  end

  def manifest_path(name)
    File.join(ENV.fetch('LEGACY_AZURE_MANIFEST_DIR'), name)
  end

  def service
    ActiveStorage.deprecator.silence do
      ActiveStorage::Service::AzureStorageService.new(
        storage_account_name: ENV.fetch('AZURITE_ACCOUNT_NAME'),
        storage_access_key: ENV.fetch('AZURITE_ACCOUNT_KEY'),
        container: container,
        storage_blob_host: ENV.fetch('AZURITE_BLOB_ENDPOINT')
      )
    end
  end
end
