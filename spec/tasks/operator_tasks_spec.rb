# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# The rake tasks production runs unattended: the release-phase storage check,
# the nightly starter-feed refresh, and the Azure health check. Each one must
# exit non-zero when its job was not done, because that exit status is the only
# thing the scheduler or the release sees.
RSpec.describe 'Operator rake tasks' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  def run_task(name)
    task = Rake::Task[name]
    task.reenable
    task.invoke
  end

  describe 'storage:verify (release phase)' do
    it 'aborts the release when the storage check fails' do
      allow(StorageVerifier).to receive(:run).and_raise(StorageVerifier::Failure, 'container missing')

      expect { run_task('storage:verify') }
        .to raise_error(SystemExit) { |exit| expect(exit.status).to eq(1) }
        .and output(/storage:verify FAILED, release aborted.*container missing/).to_stderr
    end

    it 'prints each check that passed' do
      allow(StorageVerifier).to receive(:run).and_return(['round trip ok', 'signed URL ok'])

      expect { run_task('storage:verify') }
        .to output("storage:verify: round trip ok\nstorage:verify: signed URL ok\n").to_stdout
    end

    it 'says so when the service is not Azure and there is nothing to verify' do
      allow(StorageVerifier).to receive(:run).and_return([])

      expect { run_task('storage:verify') }.to output(/not an Azure service, nothing to verify/).to_stdout
    end

    it 'is skipped only when SKIP_STORAGE_VERIFY is set' do
      allow(StorageVerifier).to receive(:run)
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with('SKIP_STORAGE_VERIFY').and_return('1')

      expect { run_task('storage:verify') }.to output(/skipped/).to_stdout
      expect(StorageVerifier).not_to have_received(:run)
    end
  end

  describe 'starter_feed:refresh_video_posts (nightly)' do
    let(:fetcher) { instance_double(StarterFeed::YoutubeFetcher, recent_uploads: [{ 'video_id' => 'abc' }]) }
    let(:refresh) { instance_double(StarterFeed::VideoRefresh) }

    before do
      allow(StarterFeed::YoutubeFetcher).to receive(:new).and_return(fetcher)
      allow(StarterFeed::VideoRefresh).to receive(:new).and_return(refresh)
    end

    it 'hands the newest uploads of the curated channels to the refresh' do
      allow(refresh).to receive(:run).and_return(true)

      run_task('starter_feed:refresh_video_posts')

      expect(StarterFeed::YoutubeFetcher).to have_received(:new)
        .with(hash_including(per_channel: 5, personalities: a_collection_including(a_kind_of(Hash))))
      expect(StarterFeed::VideoRefresh).to have_received(:new).with(hash_including(videos: [{ 'video_id' => 'abc' }]))
    end

    it 'exits non-zero when the refresh left the posts unchanged' do
      allow(refresh).to receive(:run).and_return(false)

      expect { run_task('starter_feed:refresh_video_posts') }
        .to raise_error(SystemExit) { |exit| expect(exit.status).to eq(1) }
        .and output(/left posts unchanged/).to_stderr
    end
  end

  describe 'starter_feed:backfill' do
    it 'runs the backfill with the COUNT given' do
      backfill = instance_double(StarterFeed::Backfill, run: nil)
      allow(StarterFeed::Backfill).to receive(:new).and_return(backfill)
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('COUNT', anything).and_return('7')

      run_task('starter_feed:backfill')

      expect(StarterFeed::Backfill).to have_received(:new).with(hash_including(count: 7))
      expect(backfill).to have_received(:run)
    end
  end

  describe 'azure:healthcheck' do
    def result(status, label)
      { status: status, label: label, ms: 12, detail: 'detail' }
    end

    before { require Rails.root.join('lib/azure_healthcheck') }

    it 'prints one line per service and succeeds when none failed' do
      allow(AzureHealthcheck).to receive(:run).and_return([result(:ok, 'OpenAI'), result(:skip, 'Blob Storage')])

      expect { run_task('azure:healthcheck') }
        .to output(/\[ OK \]  OpenAI.*\n\[SKIP\]  Blob Storage/).to_stdout
    end

    it 'exits non-zero when any service failed' do
      allow(AzureHealthcheck).to receive(:run).and_return([result(:ok, 'OpenAI'), result(:fail, 'Content Safety')])

      expect { run_task('azure:healthcheck') }
        .to raise_error(SystemExit) { |exit| expect(exit.status).to eq(1) }
        .and output(/\[FAIL\]  Content Safety/).to_stdout
        .and output(/azure:healthcheck failed/).to_stderr
    end
  end
end
