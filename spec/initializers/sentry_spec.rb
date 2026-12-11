# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Sentry initializer' do
  it 'samples traces at the explicit default rate instead of tracing every request' do
    skip 'SENTRY_TRACES_SAMPLE_RATE is set in this environment' if ENV.key?('SENTRY_TRACES_SAMPLE_RATE')

    expect(Sentry.configuration.traces_sample_rate).to eq(0.1)
  end

  it 'does not rely on enable_tracing (which forces a 1.0 sample rate)' do
    expect(Sentry.configuration.enable_tracing).to be_nil
  end
end
