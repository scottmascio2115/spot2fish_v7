# frozen_string_literal: true

require 'rails_helper'

# Offline checks of how production finds its storage: the `microsoft` entry of
# config/storage.yml and what is (and is no longer) in the bundle. Nothing here
# opens a connection; building an AzureBlob service only derives a signing key.
RSpec.describe 'Azure storage configuration' do
  let(:credentials) { {} }
  let(:env) { {} }
  let(:access_key) { Base64.strict_encode64('from-credentials') }

  before do
    allow(Rails.application.credentials).to receive(:dig).and_call_original
    %i[storage_account_name storage_access_key container].each do |name|
      allow(Rails.application.credentials).to receive(:dig).with(:azure_storage, name).and_return(credentials[name])
    end
    stub_const('ENV', ENV.to_hash.except('AZURE_STORAGE_ACCOUNT_NAME', 'AZURE_STORAGE_ACCESS_KEY',
                                         'AZURE_STORAGE_BLOB_HOST').merge(env))
  end

  def storage_config
    YAML.safe_load(ERB.new(Rails.root.join('config/storage.yml').read).result, aliases: true)
  end

  def microsoft
    storage_config.fetch('microsoft')
  end

  def built_service
    ActiveStorage::Service.configure(:microsoft, storage_config)
  end

  context 'with the credentials production has always used' do
    let(:credentials) do
      { storage_account_name: 'credaccount', storage_access_key: access_key, container: 'cred-container' }
    end
    let(:env) do
      { 'AZURE_STORAGE_ACCOUNT_NAME' => 'envaccount',
        'AZURE_STORAGE_ACCESS_KEY' => Base64.strict_encode64('from-env') }
    end

    it 'reads the same three keys, and credentials win over the environment' do
      expect(microsoft).to eq('service' => 'AzureBlob', 'storage_account_name' => 'credaccount',
                              'storage_access_key' => access_key, 'container' => 'cred-container',
                              'storage_blob_host' => nil)
    end

    it 'builds the azure-blob service against the same account, container and key layout' do
      service = built_service

      expect(service).to be_a(ActiveStorage::Service::AzureBlobService)
      expect(service.name).to eq(:microsoft)
      expect(service.container).to eq('cred-container')
      expect(service).not_to be_public
      expect(service.client.generate_uri('cred-container/abc123').to_s)
        .to eq('https://credaccount.blob.core.windows.net/cred-container/abc123')
    end

    it 'signs read-only URLs for <account host>/<container>/<key>, offline' do
      url = built_service.url('abc123', expires_in: 5.minutes, filename: ActiveStorage::Filename.new('a.png'),
                                        disposition: :inline, content_type: 'image/png')

      expect(url).to start_with('https://credaccount.blob.core.windows.net/cred-container/abc123?')
      expect(Rack::Utils.parse_query(URI(url).query))
        .to include('sp' => 'r', 'sr' => 'b', 'rsct' => 'image/png', 'sig' => be_present, 'se' => be_present)
    end
  end

  context 'without credentials (CI, hosts with no master key)' do
    let(:env) { { 'AZURE_STORAGE_ACCOUNT_NAME' => 'envaccount', 'AZURE_STORAGE_ACCESS_KEY' => access_key } }

    it 'falls back to the AZURE_STORAGE_* variables and the per-environment container' do
      expect(microsoft).to include('storage_account_name' => 'envaccount', 'storage_access_key' => access_key,
                                   'container' => 'spot2fish-test', 'storage_blob_host' => nil)
    end

    context 'when AZURE_STORAGE_BLOB_HOST is set (the Azurite workflow)' do
      let(:env) { super().merge('AZURE_STORAGE_BLOB_HOST' => 'http://127.0.0.1:10000/devstoreaccount1') }

      it 'talks to that host instead of Azure' do
        expect(built_service.client.generate_uri('c/k').to_s).to eq('http://127.0.0.1:10000/devstoreaccount1/c/k')
      end
    end

    context 'when AZURE_STORAGE_BLOB_HOST is blank' do
      let(:env) { super().merge('AZURE_STORAGE_BLOB_HOST' => '') }

      it 'is treated as absent' do
        expect(built_service.client.generate_uri('c/k').to_s)
          .to start_with('https://envaccount.blob.core.windows.net/')
      end
    end
  end

  context 'with neither credentials nor variables' do
    it 'refuses to build the service, so a production boot fails instead of serving broken uploads' do
      expect { built_service }.to raise_error(StandardError)
    end
  end

  it 'keeps production on the service named microsoft, the name existing blob rows carry' do
    production = Rails.root.join('config/environments/production.rb').read

    expect(production).to match(/^\s*config\.active_storage\.service = :microsoft$/)
  end

  it 'has dropped the old adapter and its dependencies from the bundle' do
    locked = Bundler.locked_gems.specs.map(&:name)

    expect(locked).to include('azure-blob')
    expect(locked).not_to include('azure-storage-blob', 'azure-storage-common')
  end

  it 'has no code left that talks to the old adapter' do
    sources = Dir[Rails.root.join('{app,lib,config}/**/*.{rb,rake,yml}')].reject { |path| path.include?('/vendor/') }
    offenders = sources.select { |path| File.read(path).match?(/Azure::Storage|AzureStorage\b|azure-storage/) }

    expect(offenders).to be_empty
  end
end
