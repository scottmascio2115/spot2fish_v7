# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Sentry initializer' do
  it 'samples traces at the explicit default rate instead of tracing every request' do
    skip 'SENTRY_TRACES_SAMPLE_RATE is set in this environment' if ENV.key?('SENTRY_TRACES_SAMPLE_RATE')

    expect(Sentry.configuration.traces_sample_rate).to eq(0.1)
  end

  it 'traces every response status, including 404s and auth failures' do
    expect(Sentry.configuration.trace_ignore_status_codes).to eq([])
  end

  it 'keeps request PII, Rails structured logs and local variables out of events' do
    config = Sentry.configuration

    expect(config.send_default_pii).to be(false)
    expect(config.include_local_variables).to be(false)
    expect(config.rails.structured_logging.enabled).to be(false)
  end

  # What the SDK is allowed to send about a request.
  let(:config) { Sentry.configuration }

  it 'does not send request bodies, cookies or query strings' do
    expect(config.send_default_pii).to be(false)
  end

  it 'keeps the raw request path out of controller breadcrumbs' do
    items = config.rails.active_support_logger_subscription_items

    %w[start_processing.action_controller process_action.action_controller].each do |name|
      expect(items[name]).to include(:controller, :action, :params)
      expect(items[name]).not_to include(:path)
    end
  end

  describe 'Referer scrubbing' do
    def event_for(env)
      request = Sentry::RequestInterface.new(
        env: Rack::MockRequest.env_for('/spots', env), send_default_pii: false, rack_env_whitelist: []
      )
      Struct.new(:request).new(request)
    end

    %i[before_send before_send_transaction].each do |hook|
      it "drops the Referer query string in #{hook}" do
        event = event_for('HTTP_REFERER' => 'https://www.example.com/discover?lat=27.95&lng=-82.45')

        result = config.public_send(hook).call(event, {})

        expect(result).to be(event)
        expect(event.request.headers['Referer']).to eq('https://www.example.com/discover')
      end
    end

    it 'passes through an event with no Referer' do
      event = event_for({})

      expect(config.before_send.call(event, {})).to be(event)
      expect(event.request.headers).not_to have_key('Referer')
    end

    it 'passes through an event that has no request' do
      event = Struct.new(:request).new(nil)

      expect(config.before_send.call(event, {})).to be(event)
    end
  end
end
