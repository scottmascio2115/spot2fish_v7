# frozen_string_literal: true

require 'rails_helper'

# The effective SDK configuration after config/initializers/sentry.rb has run.
# An SDK upgrade that renames an option makes the initializer raise at boot; one
# that changes a default shows up here.
RSpec.describe 'Sentry initializer' do
  let(:config) { Sentry.configuration }

  describe 'sampling' do
    # Never skipped: where the variable is set, the rate must be that value.
    it 'samples traces at 10% unless SENTRY_TRACES_SAMPLE_RATE says otherwise, never every request by default' do
      expected = ENV.key?('SENTRY_TRACES_SAMPLE_RATE') ? ENV.fetch('SENTRY_TRACES_SAMPLE_RATE').to_f : 0.1

      expect(config.traces_sample_rate).to eq(expected)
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

  # SENTRY_DSN and SENTRY_TRACES_SAMPLE_RATE are read once, when the
  # initializer runs, so each case boots the app afresh (BootProbe,
  # spec/support/boot_probe.rb). Two boots serve both examples. The DSN is a
  # placeholder on the reserved .invalid domain, which nothing resolves, and the
  # probe sends no event.
  describe 'boot-time variables' do
    placeholder_dsn = 'https://publickey@sentry.invalid/1'
    probe = <<~RUBY
      c = Sentry.configuration
      { 'dsn_host' => c.dsn&.host, 'dsn_valid' => c.dsn&.valid?, 'sending_allowed' => c.sending_allowed?,
        'traces_sample_rate' => c.traces_sample_rate, 'tracing_enabled' => c.tracing_enabled? }
    RUBY
    boots = {}

    # Each boot is [probe result, everything the child printed].
    define_method(:boot) do |env|
      boots[env] ||= BootProbe.read_with_output(
        rails_env: 'test', script: probe, env:,
        unset: %w[SOLID_QUEUE_SHUTDOWN_TIMEOUT SENTRY_DSN SENTRY_TRACES_SAMPLE_RATE]
      )
    end

    let(:without_dsn_boot) { boot('SENTRY_TRACES_SAMPLE_RATE' => 'abc') }
    let(:with_dsn_boot) { boot('SENTRY_DSN' => placeholder_dsn, 'SENTRY_TRACES_SAMPLE_RATE' => '10') }
    let(:without_dsn) { without_dsn_boot.first }
    let(:with_dsn) { with_dsn_boot.first }
    let(:without_dsn_output) { without_dsn_boot.last }
    let(:with_dsn_output) { with_dsn_boot.last }

    it 'SENTRY_DSN: absent leaves Sentry unable to send; present enables it' do
      expect(without_dsn).to include('dsn_host' => nil, 'sending_allowed' => false, 'tracing_enabled' => false)
      expect(with_dsn).to include('dsn_host' => 'sentry.invalid', 'dsn_valid' => true, 'sending_allowed' => true)
    end

    # "abc".to_f used to be 0.0 (no tracing), and 10 (meant as 10%?) was kept
    # as 10.0, which sentry-ruby 7.3 treats as no sampler at all. Both now fall
    # back to the 10% default with a boot warning naming only the variable;
    # nothing is clamped (1.0 would trace every request and spend Sentry quota).
    it 'SENTRY_TRACES_SAMPLE_RATE: a non-number or an out-of-range number falls back to 10%' do
      expect(without_dsn).to include('traces_sample_rate' => 0.1)
      expect(with_dsn).to include('traces_sample_rate' => 0.1, 'sending_allowed' => true, 'tracing_enabled' => true)

      warning = '[boot] SENTRY_TRACES_SAMPLE_RATE is not a valid number in 0.0..1.0; using 0.1'
      [without_dsn_output, with_dsn_output].each do |output|
        # The one line naming the variable is the warning, which has no value in it.
        expect(output.lines.grep(/SENTRY_TRACES_SAMPLE_RATE/).map(&:chomp)).to eq([warning])
      end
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

    # Off by default in sentry-rails. Without it an error handed to
    # Rails.error (by the app, Solid Queue or Rails itself) reaches nobody.
    it 'forwards Rails.error reports to Sentry' do
      expect(config.rails.register_error_subscriber).to be(true)
      subscribers = Rails.error.instance_variable_get(:@subscribers)
      expect(subscribers.grep(Sentry::Rails::ErrorSubscriber).size).to eq(1)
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

    it 'keeps the redirect target out of redirect breadcrumbs' do
      expect(items['redirect_to.action_controller']).to eq([:status])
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

    it 'removes the Referer and returns the event itself' do
      event = error_event('HTTP_REFERER' => 'https://www.example.com/discover?lat=27.95&lng=-82.45',
                          'HTTP_USER_AGENT' => 'SpecBrowser/1.0')
      others = event.request.headers.except('Referer')
      expect(event.request.headers).to have_key('Referer')

      expect(config.before_send.call(event, {})).to be(event)
      expect(event.request.headers).to eq(others)
      expect(others).to include('User-Agent' => 'SpecBrowser/1.0')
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

    describe 'the context of an error reported through Rails.error' do
      def scrubbed(context)
        event = Sentry::ErrorEvent.new(configuration: config)
        event.contexts['rails.error'] = context
        config.before_send.call(event, {}).contexts['rails.error']
      end

      it 'sends integers, booleans, symbols, nil and times as they are' do
        at = Time.utc(2026, 12, 11, 8, 30)

        expect(scrubbed(attempt: 3, final: true, retry: false, kind: :recurring, owner: nil, at: at, on: at.to_date))
          .to eq(attempt: 3, final: true, retry: false, kind: :recurring, owner: nil,
                 at: '2026-12-11T08:30:00Z', on: '2026-12-11')
      end

      it 'sends an object as its class name only' do
        user = User.new(email: 'angler@example.com')

        expect(scrubbed(controller: FeedController.new, user: user, model: Spot, lat: BigDecimal('27.951234')))
          .to eq(controller: 'FeedController', user: 'User', model: 'Spot', lat: 'BigDecimal')
      end

      it 'filters every string, float, hash and array, whatever the key is called' do
        context = { note: 'angler@example.com', lat: 27.951234, params: { token: 'abc' }, ids: [1, 2] }

        expect(scrubbed(context).values).to all(eq('[Filtered]'))
        expect(scrubbed(context).keys).to eq(context.keys)
      end

      it 'leaves the other contexts, and an event without that context, alone' do
        event = Sentry::ErrorEvent.new(configuration: config)
        event.contexts['os'] = { name: 'Linux' }

        expect(config.before_send.call(event, {}).contexts).to eq('os' => { name: 'Linux' })
        event.contexts['rails.error'] = 'not a hash'
        expect(config.before_send.call(event, {}).contexts['rails.error']).to eq('not a hash')
      end
    end

    # S2F-175: /c/<token> opens a catch for anyone who holds it.
    describe 'the address of a shared catch' do
      # As the app signs one: two dashes, then 64 hex digits.
      let(:signature) { 'a1B2' * 16 }

      def scrubbed(event)
        config.before_send.call(event, {})
      end

      def event_at(address, **breadcrumb)
        error_event.tap do |event|
          event.request.url = "https://www.example.com#{address}"
          event.transaction = address
          event.breadcrumbs = Sentry::BreadcrumbBuffer.new(5)
          event.breadcrumbs.record(Sentry::Breadcrumb.new(**breadcrumb))
        end
      end

      it 'filters what follows /c/ in the request URL, transaction name, breadcrumbs and spans', :aggregate_failures do
        { '/c/tok--sig' => '/c/[Filtered]', '/c/tok--sig/photo.jpg' => '/c/[Filtered]',
          '/c/tok--sig/more' => '/c/[Filtered]', '//c//tok--sig/' => '//c//[Filtered]',
          '/C/tok--sig' => '/C/[Filtered]', '%2Fc%2ftok--sig%2Fphoto' => '%2Fc%2f[Filtered]',
          "/c/tok\xFF--sig" => '/c/[Filtered]',
          # A token anywhere else, by its own shape.
          "/%63/tok--#{signature}" => '/%63/[Filtered]', "/c%252Ftok%2D%2d#{signature}" => '/[Filtered]',
          "/tok--#{signature}/more" => '/[Filtered]/more' }.each do |address, filtered|
          event = scrubbed(event_at(address, message: "GET #{address} 200", data: { path: address, status: 200,
                                                                                    'to' => { url: [address] } }))
          expect(event.request.url).to eq("https://www.example.com#{filtered}")
          expect(event.transaction).to eq(filtered)
          crumb = event.breadcrumbs.peek
          # The SDK itself empties a message that is not valid UTF-8.
          expect(crumb.message).to eq(address.valid_encoding? ? "GET #{filtered} 200" : '')
          expect(crumb.data).to eq(path: filtered, status: 200, 'to' => { url: [filtered] })

          spans = [{ op: 'http.server', description: "GET #{address}?a=1",
                     data: { path: "#{address}?a=1", 'http' => { 'url' => address, 'status' => 200 } } }]
          expect(scrubbed(transaction_class.new(nil, spans)).spans)
            .to eq([{ op: 'http.server', description: "GET #{filtered}?a=1",
                      data: { path: filtered, 'http' => { 'url' => filtered, 'status' => 200 } } }])
        end
      end

      it 'leaves other addresses alone', :aggregate_failures do
        ['/catches/12', '/c', '/c/', '/discover?type=c', '/spots/3/c-dock', '/abc/12', 'CatchSharesController#show',
         '/blog/one--two', "/tok--#{signature[0, 63]}", "/assets/tok-#{signature}"]
          .each do |address|
          event = scrubbed(event_at(address, message: address, data: { path: address }))
          expect(event.request.url).to eq("https://www.example.com#{address}")
          expect(event.transaction).to eq(address)
          expect(event.breadcrumbs.peek).to have_attributes(message: address, data: { path: address })

          spans = [{ op: 'http.client', description: address, data: { 'url' => address } }]
          expect(scrubbed(transaction_class.new(nil, spans)).spans)
            .to eq([{ op: 'http.client', description: address, data: { 'url' => address } }])
        end
      end

      it 'never raises on an event with parts missing' do
        event = error_event
        event.add_exception_interface(ArgumentError.new('boom'), mechanism: Sentry::Mechanism.new)
        event.exception.values.sole.value = nil
        [[nil, nil, nil], [nil, :symbol, Sentry::BreadcrumbBuffer.new(2)], [12, 'name', [nil, 'crumb']]]
          .each do |url, name, crumbs|
          event.request.url = url
          event.transaction = name
          event.breadcrumbs = crumbs

          expect(scrubbed(event)).to be(event)
          expect([event.request.url, event.transaction]).to eq([url, name])
        end
      end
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
