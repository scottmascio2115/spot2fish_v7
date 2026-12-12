# frozen_string_literal: true

require 'rails_helper'
require 'rack/mock'

# The pieces of the production log format (lib/structured_log.rb), one at a
# time. spec/requests/structured_log_spec.rb runs real requests through them,
# and the post-deploy-check workflow reads the log of a production boot.
RSpec.describe StructuredLog do
  let(:io) { StringIO.new }
  let(:logger) { described_class.logger(io) }

  def lines
    io.string.lines.map { |line| JSON.parse(line) }
  end

  describe 'the formatter' do
    it 'writes one JSON object per line with the time, level, environment and release' do
      logger.info('first')
      logger.warn('second')

      expect(io.string.lines.size).to eq(2)
      expect(lines.first).to include('level' => 'INFO', 'message' => 'first', 'env' => 'test')
      expect(lines.first['time']).to match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z\z/)
      expect(lines.first['revision']).to eq(AppRevision.current[0, 12])
      expect(lines.last).to include('level' => 'WARN', 'message' => 'second')
    end

    it 'merges a hash into the line instead of quoting it' do
      logger.info({ event: 'request', status: 200 })

      expect(lines.sole).to include('event' => 'request', 'status' => 200)
      expect(lines.sole).not_to have_key('message')
    end

    it 'keeps a multi-line message (a stack trace) on one line' do
      logger.error("boom\n  app/models/spot.rb:12\n  app/controllers/spots_controller.rb:40")

      expect(io.string.lines.size).to eq(1)
      expect(lines.sole['message']).to include("\n  app/models/spot.rb:12")
    end

    it 'survives bytes that are not valid UTF-8 and objects that are not strings' do
      logger.info("caf\xE9 \xFF".b)
      logger.info(nil)
      logger.info(StandardError.new('an error object'))

      expect(lines.map { |line| line['message'] }).to eq(['caf? ?', 'nil', '#<StandardError: an error object>'])
    end

    it 'cuts an enormous message short' do
      logger.info('x' * 50_000)

      expect(lines.sole['message'].length).to eq(described_class::MAX_MESSAGE + 3)
    end

    it 'never raises into the code that logged' do
      allow(described_class).to receive(:context).and_raise(NoMethodError)

      expect { logger.info('still fine') }.not_to raise_error
      expect(lines.sole).to include('level' => 'ERROR', 'message' => 'unloggable entry: NoMethodError')
    end

    it 'adds the job to lines written while a job runs' do
      stub_const('LoggingJob', Class.new(ApplicationJob) do
        cattr_accessor :log

        def perform
          log.info('inside the job')
        end
      end)
      LoggingJob.log = logger

      job = LoggingJob.new
      job.perform_now

      expect(lines.sole).to include('message' => 'inside the job', 'job' => 'LoggingJob', 'job_id' => job.job_id)
    end
  end

  describe 'the request-start line (replaces "Started GET ... for <ip>")' do
    let(:app) { described_class::RequestLogger.new(->(_env) { [200, {}, ['ok']] }) }
    let(:env) do
      Rack::MockRequest.env_for(
        '/discover?lat=27.951234&lng=-82.456789&email=angler%40example.com',
        'REMOTE_ADDR' => '203.0.113.77', 'action_dispatch.request_id' => 'req-1234'
      )
    end

    around do |example|
      Rails.logger.broadcast_to(logger)
      example.run
    ensure
      Rails.logger.stop_broadcasting_to(logger)
    end

    it 'has the method, the path and the request id, and nothing else from the request' do
      app.call(env)

      expect(lines.sole).to include('event' => 'request_started', 'method' => 'GET', 'path' => '/discover',
                                    'request_id' => 'req-1234')
      expect(io.string).not_to match(/27\.951234|82\.456789|angler|203\.0\.113\.77|Started/)
    end

    it 'puts the request id on every line written during the request, and on none after it' do
      inner = lambda do |_env|
        logger.info('during')
        [200, {}, ['ok']]
      end
      described_class::RequestLogger.new(inner).call(env)
      logger.info('after')

      expect(lines.map { |line| line['request_id'] }).to eq(['req-1234', 'req-1234', nil])
    end

    it 'forgets the request id when the app raises' do
      failing = described_class::RequestLogger.new(->(_env) { raise 'boom' })

      expect { failing.call(env) }.to raise_error('boom')
      logger.info('after')

      expect(lines.last).not_to have_key('request_id')
    end
  end

  describe '.scrub_path' do
    it 'drops the query string' do
      expect(described_class.scrub_path('/discover?lat=27.95&lng=-82.45')).to eq('/discover')
    end

    it 'leaves ordinary paths, ids and slugs alone' do
      ['/', '/spots/42', '/fishing-spots/florida/tampa', '/profiles/7/followers',
       '/fishing-spots/lake-winnipesaukee-public-boat-ramp-and-fishing-pier-new-hampshire'].each do |path|
        expect(described_class.scrub_path(path)).to eq(path)
      end
    end

    it 'replaces a signed Active Storage id, which is a bearer token for the file' do
      signed = 'eyJfcmFpbHMiOnsiZGF0YSI6MTIzLCJwdXIiOiJibG9iX2lkIn19--0f3a9c1d2b4e5f60718293a4b5c6d7e8f9012345'
      path = "/rails/active_storage/blobs/redirect/#{signed}/catch.jpg"

      expect(described_class.scrub_path(path)).to eq('/rails/active_storage/blobs/redirect/[FILTERED]/catch.jpg')
      expect(described_class.scrub_path(path, { signed_id: signed, filename: 'catch' }))
        .to eq('/rails/active_storage/blobs/redirect/[FILTERED]/catch.jpg')
    end

    it 'replaces a short path parameter that config.filter_parameters filters' do
      expect(described_class.scrub_path('/unlock/abc123', { controller: 'x', action: 'y', token: 'abc123' }))
        .to eq('/unlock/[FILTERED]')
    end

    it 'replaces a device token used as a resource id' do
      expect(described_class.scrub_path("/api/v1/device_tokens/#{'ab12' * 16}"))
        .to eq('/api/v1/device_tokens/[FILTERED]')
    end
  end

  describe '.user_ref' do
    it 'is stable for one member and different for another' do
      expect(described_class.user_ref(42)).to eq(described_class.user_ref('42'))
      expect(described_class.user_ref(42)).not_to eq(described_class.user_ref(43))
    end

    it 'is an opaque reference, not the id' do
      expect(described_class.user_ref(1_234_567)).to match(/\Au_\h{12}\z/)
      expect(described_class.user_ref(1_234_567)).not_to include('1234567')
    end

    it 'is nothing for a visitor' do
      expect(described_class.user_ref(nil)).to be_nil
    end
  end

  describe 'production configuration' do
    let(:production) { Rails.root.join('config/environments/production.rb').read }

    it 'logs JSON to STDOUT unless LOG_FORMAT=plain' do
      expect(production).to include('config.logger = StructuredLog.logger($stdout)',
                                    'config.middleware.swap Rails::Rack::Logger, StructuredLog::RequestLogger',
                                    "if ENV['LOG_FORMAT'] == 'plain'")
    end

    it 'does not switch the format on outside production' do
      expect(Rails.application.config.x.structured_log).not_to be(true)
    end
  end
end
