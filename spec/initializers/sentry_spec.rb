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
end
