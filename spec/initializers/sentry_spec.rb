# frozen_string_literal: true

require 'rails_helper'

# The effective SDK configuration after config/initializers/sentry.rb has run.
# An SDK upgrade that renames an option makes the initializer raise at boot; one
# that changes a default shows up here.
RSpec.describe 'Sentry initializer' do
  let(:config) { Sentry.configuration }

  describe 'sampling' do
    it 'samples traces at the explicit default rate instead of tracing every request' do
      # Only skips on a machine that overrides the rate; CI does not set it.
      skip 'SENTRY_TRACES_SAMPLE_RATE is set in this environment' if ENV.key?('SENTRY_TRACES_SAMPLE_RATE') # rubocop:disable RSpec/Pending

      expect(config.traces_sample_rate).to eq(0.1)
    end

    it 'has no custom sampler overriding that rate' do
      expect(config.traces_sampler).to be_nil
    end

    it 'sends every error (errors are not sampled)' do
      expect(config.sample_rate).to eq(1.0)
    end

    it 'leaves profiling off' do
      expect(config.profiles_sample_rate).to be_nil
    end

    it 'traces every response status, including 404s and auth failures' do
      expect(config.trace_ignore_status_codes).to eq([])
    end
  end

  describe 'what the SDK may collect' do
    it 'keeps send_default_pii off' do
      expect(config.send_default_pii).to be(false)
    end

    # sentry-ruby 7 derives these from send_default_pii = false. They are
    # pinned so a new default in a later release cannot widen them unnoticed.
    it 'collects no user info, cookies, bodies, query strings, query data or queue arguments' do
      data = config.data_collection

      expect(data.user_info).to be(false)
      expect(data.cookies.mode).to eq(:off)
      expect(data.url_query_params.mode).to eq(:off)
      expect(data.http_bodies).to eq([])
      expect(data.database_query_data).to be(false)
      expect(data.queues).to be(false)
    end

    it 'masks sensitive request and response headers' do
      headers = config.data_collection.http_headers

      expect(headers.request.mode).to eq(:deny_list)
      expect(headers.response.mode).to eq(:deny_list)
      expect(headers.request.terms).to include('forwarded', '-ip', 'remote')
    end

    it 'keeps local variables, Rails structured logs and the std-lib logger patch off' do
      expect(config.include_local_variables).to be(false)
      expect(config.data_collection.collect_stack_frame_variables?).to be(false)
      expect(config.rails.structured_logging.enabled).to be(false)
      expect(config.enabled_patches).not_to include(:logger, :std_lib_logger)
    end

    it 'does not forward Rails.error.report to Sentry (unchanged: off by default)' do
      expect(config.rails.register_error_subscriber).to be(false)
    end

    it 'reports rescued exceptions and skips no job adapter' do
      expect(config.rails.report_rescued_exceptions).to be(true)
      expect(config.rails.skippable_job_adapters).to eq([])
      expect(config.rails.active_job_report_on_retry_error).to be(false)
    end

    it 'records breadcrumbs from Active Support notifications only' do
      expect(config.breadcrumbs_logger).to eq([:active_support_logger])
    end
  end

  describe 'breadcrumb items' do
    let(:items) { config.rails.active_support_logger_subscription_items }

    it 'keeps the raw request path and parameters out of controller breadcrumbs' do
      %w[start_processing.action_controller process_action.action_controller].each do |name|
        expect(items[name]).to include(:controller, :action)
        expect(items[name]).not_to include(:path)
      end
    end

    it 'keeps cache keys out of every cache and fragment breadcrumb' do
      cache_items = items.select { |name, _| name.start_with?('cache_') || name.include?('_fragment') }

      expect(cache_items.keys).to include('cache_read.active_support', 'cache_write.active_support',
                                          'read_fragment.action_controller')
      expect(cache_items.values).to all(satisfy { |fields| fields.exclude?(:key) })
      expect(items['cache_read.active_support']).to include(:store, :hit)
    end
  end

  describe 'the before_send hooks' do
    # Shaped like Sentry::TransactionEvent as far as the hook reads it: spans
    # are hashes with symbol keys (spec/sentry/request_reporting_spec.rb checks
    # that against real transactions).
    let(:transaction_class) { Struct.new(:request, :spans) }
    let(:transaction_event) do
      transaction_class.new(nil, [
                              { op: 'view.process_action.action_controller',
                                data: { path: '/users/sign_in?near_lat=27.95&near_lng=-82.45' } },
                              { op: 'cache.put', data: { 'cache.key' => ['rack::attack:1:logins/ip:203.0.113.7'],
                                                         'cache.hit' => false } },
                              { op: 'db.sql.active_record', data: {} },
                              { op: 'template.render_template.action_view' }
                            ])
    end

    def error_event(env = {})
      Sentry::ErrorEvent.new(configuration: config).tap do |event|
        event.rack_env = Rack::MockRequest.env_for('/spots', env)
      end
    end

    it 'uses the same hook for errors and transactions' do
      expect(config.before_send).to respond_to(:call)
      expect(config.before_send_transaction).to be(config.before_send)
    end

    it 'drops the Referer query string and returns the event itself' do
      event = error_event('HTTP_REFERER' => 'https://www.example.com/discover?lat=27.95&lng=-82.45')

      expect(config.before_send.call(event, {})).to be(event)
      expect(event.request.headers['Referer']).to eq('https://www.example.com/discover')
    end

    it 'passes through an event with no Referer' do
      event = error_event

      expect(config.before_send.call(event, {})).to be(event)
      expect(event.request.headers).not_to have_key('Referer')
    end

    it 'passes through an event that has no request (a job, a console capture)' do
      event = Sentry::ErrorEvent.new(configuration: config)

      expect(event.request).to be_nil
      expect(config.before_send.call(event, {})).to be(event)
    end

    it 'strips the query string from controller span paths' do
      result = config.before_send_transaction.call(transaction_event, {})

      expect(result).to be(transaction_event)
      expect(result.spans.first[:data]).to eq(path: '/users/sign_in')
    end

    it 'removes the cache key from cache spans and keeps the rest of the span' do
      result = config.before_send_transaction.call(transaction_event, {})

      expect(result.spans[1]).to eq(op: 'cache.put', data: { 'cache.hit' => false })
    end

    it 'leaves other spans alone' do
      result = config.before_send_transaction.call(transaction_event, {})

      expect(result.spans.drop(2)).to eq([{ op: 'db.sql.active_record', data: {} },
                                          { op: 'template.render_template.action_view' }])
    end

    # From 7.1 the SDK swallows an exception raised by a hook and drops the
    # event, so a hook that trips on an odd payload would lose reports silently.
    it 'never raises on unexpected shapes' do
      odd = [nil, [], [nil, 'span', { data: nil }, { data: 'text' }, { data: { path: nil } }]]

      odd.each do |spans|
        event = transaction_class.new(nil, spans)

        expect(config.before_send_transaction.call(event, {})).to be(event)
      end
    end
  end
end
