# frozen_string_literal: true

require 'rails_helper'

# What every Sentry event says about where it came from (lib/sentry_context.rb):
# the release, the environment, the request, the job. And what it must not
# carry: job arguments, or the values written into SQL text. The SDK runs for
# real here; only the network transport is replaced.
RSpec.describe 'Sentry error context', :sentry_capture do
  let(:sha) { 'a3f1c9e07b2d4f6a8c0e1b3d5f7a9c2e4b6d8f01' }

  describe 'the release' do
    it 'is the commit AppRevision reports, on a fresh configuration' do
      configuration = Sentry::Configuration.new
      SentryContext.install(configuration, revision: sha)

      expect(configuration.release).to eq(sha)
    end

    it 'is left to the SDK when the app cannot name its commit' do
      configuration = Sentry::Configuration.new
      configuration.release = 'detected-by-the-sdk'
      SentryContext.install(configuration, revision: AppRevision::UNKNOWN)

      expect(configuration.release).to eq('detected-by-the-sdk')
    end

    it 'is on the event that is sent, with the environment' do
      Sentry.configuration.release = sha

      Sentry.capture_message('release probe')

      expect(sent(sentry_error_events.sole)).to include('release' => sha, 'environment' => 'test')
    ensure
      Sentry.configuration.release = nil
    end
  end

  describe 'the hooks' do
    let(:configuration) { Sentry::Configuration.new }

    it 'wraps the hook sentry.rb configured and still runs it' do
      seen = []
      configuration.before_send = lambda do |event, _hint|
        seen << event
        event
      end
      SentryContext.install(configuration, revision: sha)
      event = Sentry::ErrorEvent.new(configuration: configuration)

      expect(configuration.before_send.call(event, {})).to be(event)
      expect(seen).to eq([event])
    end

    it 'lets the wrapped hook drop an event' do
      configuration.before_send = ->(_event, _hint) {}
      SentryContext.install(configuration, revision: sha)

      expect(configuration.before_send.call(Sentry::ErrorEvent.new(configuration: configuration), {})).to be_nil
    end

    it 'works when no hook was configured' do
      SentryContext.install(configuration, revision: sha)
      event = Sentry::ErrorEvent.new(configuration: configuration)

      expect(configuration.before_send.call(event, {})).to be(event)
    end

    it 'is installed on the app configuration, around the scrubbing hook, for errors and transactions' do
      expect(Sentry.configuration.before_send.source_location.first).to end_with('lib/sentry_context.rb')
      expect(Sentry.configuration.before_send_transaction).to be(Sentry.configuration.before_send)
    end
  end

  describe 'an error inside a request', type: :request do
    it 'is tagged with the request id' do
      sign_in create(:user, :admin)

      expect { get '/admin/sentry_test' }.to raise_error(RuntimeError)

      expect(sent(sentry_error_events.sole)['tags']['request_id']).to match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
    end

    it 'carries the same id as the response header, so the event can be matched to the request log line' do
      allow(TurnstileVerifier).to receive_messages(configured?: true, secret_key: 'turnstile-secret-value')
      allow(TurnstileVerifier).to receive(:post).and_raise(Net::OpenTimeout, 'execution expired')

      post ai_fishing_guide_path, params: { prompt: 'any tips?', 'cf-turnstile-response' => 'token' },
                                  headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }

      expect(response).to have_http_status(:ok)
      expect(sent(sentry_error_events.sole)['tags']['request_id']).to eq(response.headers['X-Request-Id'])
    end
  end

  describe 'an error inside a job' do
    around do |example|
      original = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :solid_queue
      example.run
    ensure
      ActiveJob::Base.queue_adapter = original
    end

    before do
      SolidQueue::Job.destroy_all
      # rubocop:disable Rails/ApplicationJob -- the point: a job without ApplicationJob's rescue, like Rails' own
      stub_const('PlainFailingJob', Class.new(ActiveJob::Base) do
        # rubocop:enable Rails/ApplicationJob
        queue_as :mailers

        def perform(_email, _note)
          raise ArgumentError, 'plain job failed'
        end
      end)
      stub_const('AppFailingJob', Class.new(ApplicationJob) do
        def perform(_email)
          raise KeyError, 'app job failed'
        end
      end)
    end

    def work_off
      worker = SolidQueue::Worker.new(queues: '*', threads: 1, polling_interval: 0.01)
      worker.mode = :inline
      worker.start
    end

    it 'tags a job ApplicationJob reported and dropped with its class and queue' do
      AppFailingJob.perform_later('private.person@example.com')
      work_off

      event = sent(sentry_error_events.sole)
      expect(event['tags']).to include('job_class' => 'AppFailingJob', 'queue' => 'default')
      expect(event['exception']['values'].last['type']).to eq('KeyError')
      expect(everything_sent).not_to include('private.person@example.com')
    end

    it 'tags a job nothing rescued (Rails\' own jobs) the same way' do
      PlainFailingJob.perform_later('private.person@example.com', 'secret note 7781')
      work_off

      event = sent(sentry_error_events.sole)
      expect(event['tags']).to include('job_class' => 'PlainFailingJob', 'queue' => 'mailers')
      expect(everything_sent).not_to include('private.person@example.com')
      expect(everything_sent).not_to include('secret note')
    end

    it 'takes job arguments off the event even when the SDK is told to collect them' do
      Sentry.configuration.data_collection.queues = true
      PlainFailingJob.perform_later('private.person@example.com', 'secret note 7781')
      work_off

      expect(sentry_error_events.size).to eq(1)
      expect(everything_sent).not_to include('private.person@example.com')
      expect(everything_sent).not_to include('secret note')
    ensure
      Sentry.configuration.data_collection.queues = false
    end

    it 'keeps arguments out of the job log lines' do
      log = StringIO.new
      logger = ActiveSupport::Logger.new(log)
      original = ActiveJob::Base.logger
      ActiveJob::Base.logger = logger
      AppFailingJob.perform_later('private.person@example.com')
      work_off

      expect(log.string).to include('AppFailingJob')
      expect(log.string).not_to include('private.person@example.com')
    ensure
      ActiveJob::Base.logger = original
    end
  end

  describe 'SQL text' do
    let(:lat) { '27.951234' }
    let(:lng) { '-82.456789' }

    it 'replaces quoted strings and decimal numbers, and keeps the shape of the statement' do
      sql = 'SELECT spots.* FROM spots WHERE earth_distance(ll_to_earth(27.951234, -82.456789), x) <= 40000.0 ' \
            "AND email = 'angler@example.com' AND note = 'it''s here' AND id = 42 LIMIT 20"

      expect(SentryContext.scrub_sql(sql)).to eq(
        'SELECT spots.* FROM spots WHERE earth_distance(ll_to_earth(?, ?), x) <= ? ' \
        "AND email = '?' AND note = '?' AND id = 42 LIMIT 20"
      )
    end

    it 'keeps the position of a "near me" search out of an error\'s breadcrumbs' do
      Spot.near(lat, lng, 40_000).to_a

      Sentry.capture_message('after a near-me query')

      event = sent(sentry_error_events.sole)
      queries = event['breadcrumbs']['values'].select { |crumb| crumb['category'] == 'sql.active_record' }
      expect(queries.map { |crumb| crumb.dig('data', 'sql') }).to include(a_string_including('ll_to_earth(?, ?)'))
      expect(everything_sent).not_to include(lat)
      expect(everything_sent).not_to include('82.456789')
    end

    it 'keeps it out of the query spans of a traced request', sentry_traces: 1.0, type: :request do
      sign_in create(:user)

      get discover_path, params: { lat: lat, lng: lng }

      expect(response).to have_http_status(:ok)
      spans = sentry_transactions.flat_map { |transaction| sent(transaction)['spans'] }
      expect(spans.map { |span| span['description'].to_s }).to include(a_string_including('ll_to_earth(?, ?)'))
      expect(everything_sent).not_to include(lat)
      expect(everything_sent).not_to include('82.456789')
    end
  end

  describe 'Turnstile verification failing (capture_exception with level and tags)' do
    it 'is reported as a warning tagged turnstile, without the token' do
      allow(TurnstileVerifier).to receive_messages(configured?: true, secret_key: 'turnstile-secret-value')
      allow(TurnstileVerifier).to receive(:post).and_raise(Net::OpenTimeout, 'execution expired')

      expect(TurnstileVerifier.verify('visitor-token-5512', remoteip: '203.0.113.9')).to be(false)

      event = sent(sentry_error_events.sole)
      expect(event['level']).to eq('warning')
      expect(event['tags']).to include('source' => 'turnstile')
      expect(event['exception']['values'].last['type']).to eq('Net::OpenTimeout')
      expect(everything_sent).not_to include('visitor-token-5512')
      expect(everything_sent).not_to include('turnstile-secret-value')
      expect(everything_sent).not_to include('203.0.113.9')
    end
  end
end
