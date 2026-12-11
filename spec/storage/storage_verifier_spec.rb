# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# The release-phase guard (Procfile: `rails storage:verify db:migrate`). An
# emulator cannot vouch for the real storage account's key, firewall or
# container, so the app checks them itself on every deploy, before the new
# release takes traffic. These specs prove the check passes on a healthy
# service and aborts on each way the real account could be wrong.
RSpec.describe StorageVerifier, :azurite do
  before(:context) { @service = AzuriteHelper.start('verify') }

  after(:context) { AzuriteHelper.drop_container(@service) if @service }

  let(:service) { @service }
  let(:wrong_key) { Base64.strict_encode64(SecureRandom.random_bytes(64)) }

  def probes(in_service = service)
    in_service.client.list_blobs(prefix: described_class::PROBE_PREFIX).to_a
  end

  # A blob row as an earlier release left it, with or without its file.
  def stored_blob(body, age: 2.hours, upload: true, checksum: Digest::MD5.base64digest(body))
    key = SecureRandom.base36(28)
    service.upload(key, StringIO.new(body), checksum: Digest::MD5.base64digest(body)) if upload
    ActiveStorage::Blob.create!(key:, filename: 'old.bin', byte_size: body.bytesize, checksum:,
                                content_type: 'application/octet-stream', service_name: 'microsoft',
                                created_at: age.ago)
  end

  around do |example|
    AzuriteHelper.with_app_storage(service) { example.run }
  end

  it 'does nothing for a non-Azure service (development, test)' do
    expect(described_class.run(service: ActiveStorage::Service::DiskService.new(root: Dir.tmpdir))).to eq([])
  end

  it 'passes on a healthy service and leaves no probe file behind' do
    lines = described_class.run(service:)

    expect(lines.first).to match(/round trip OK \(container #{service.container}\)/)
    expect(lines).to include('no stored files yet, nothing older to check')
    expect(probes).to be_empty
  end

  it 'finds files stored by earlier releases and verifies one byte for byte' do
    stored_blob('an older upload')
    stored_blob('another older upload, longer')

    lines = described_class.run(service:)

    expect(lines).to include("2 of the 2 most recent stored files found in container #{service.container}",
                             'an existing stored file downloaded intact (15 bytes)')
  end

  it 'tolerates some missing files as long as the container is clearly the right one' do
    stored_blob('present')
    stored_blob('never uploaded', upload: false)

    expect(described_class.run(service:)).to include(/1 of the 2 most recent stored files found/)
  end

  it 'ignores uploads still in flight' do
    stored_blob('just now', age: 1.minute, upload: false)

    expect(described_class.run(service:)).to include('no stored files yet, nothing older to check')
  end

  it 'fails when none of the existing files are where this release looks for them' do
    2.times { |n| stored_blob("gone #{n}", upload: false) }

    expect { described_class.run(service:) }
      .to raise_error(described_class::Failure, /none of the 2 most recent stored files exist.*wrong container/)
    expect(probes).to be_empty
  end

  it 'fails when an existing file no longer matches its recorded checksum' do
    stored_blob('tampered', checksum: Digest::MD5.base64digest('original'))

    expect { described_class.run(service:) }.to raise_error(described_class::Failure, /checksum that does not match/)
  end

  it 'fails, naming the key, when the access key is wrong' do
    impostor = AzuriteHelper.build_service(container: service.container, storage_access_key: wrong_key)

    expect { described_class.run(service: impostor) }
      .to raise_error(described_class::Failure, /ForbiddenError.*access key or account name is wrong/)
    expect(probes).to be_empty
  end

  it 'fails, naming the container, when the container does not exist' do
    nowhere = AzuriteHelper.build_service(container: AzuriteHelper.unique_container('absent'))

    expect { described_class.run(service: nowhere) }
      .to raise_error(described_class::Failure, /#{nowhere.container}.*container does not exist/)
  end

  it 'fails when the storage host cannot be reached' do
    server = TCPServer.new('127.0.0.1', 0)
    port = server.addr[1]
    server.close
    unreachable = AzuriteHelper.build_service(container: 'any',
                                              storage_blob_host: "http://127.0.0.1:#{port}/devstoreaccount1")

    expect { described_class.run(service: unreachable) }
      .to raise_error(described_class::Failure, /could not be reached/)
  end

  it 'fails when a signed URL is refused even though uploads work, and still removes the probe' do
    refused = instance_double(Net::HTTPForbidden, code: '403', body: '')
    allow(described_class).to receive(:http_get).and_return(refused)

    expect { described_class.run(service:) }
      .to raise_error(described_class::Failure, /signed URL was refused with HTTP 403/)
    expect(probes).to be_empty
  end

  it 'fails instead of hanging when storage never answers' do
    stub_const("#{described_class}::TIMEOUT", 0.2)
    # sleep-ok: stands in for a storage service that never answers, to prove the verifier's own time limit.
    allow(service).to receive(:upload) { sleep 2 }

    expect { described_class.run(service:) }.to raise_error(described_class::Failure, /did not answer within/)
  end

  describe 'rake storage:verify' do
    before(:context) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

    let(:task) { Rake::Task['storage:verify'] }

    before { task.reenable }

    it 'prints each passed check' do
      expect { task.invoke }.to output(/storage:verify: upload, download and signed URL round trip OK/).to_stdout
    end

    it 'aborts with a non-zero exit and the reason, so the release phase stops the deploy' do
      2.times { |n| stored_blob("gone #{n}", upload: false) }

      expect { task.invoke }
        .to raise_error(SystemExit) { |exit| expect(exit.status).to eq(1) }
        .and output(/storage:verify FAILED, release aborted.*none of the 2 most recent/).to_stderr
    end

    it 'can be switched off in an emergency with SKIP_STORAGE_VERIFY' do
      stub_const('ENV', ENV.to_hash.merge('SKIP_STORAGE_VERIFY' => '1'))
      2.times { |n| stored_blob("gone #{n}", upload: false) }

      expect { task.invoke }.to output(/skipped/).to_stdout
    end
  end

  it 'runs before the migration in the release phase' do
    expect(Rails.root.join('Procfile').read).to match(/^release: bundle exec rails storage:verify db:migrate$/)
  end
end
