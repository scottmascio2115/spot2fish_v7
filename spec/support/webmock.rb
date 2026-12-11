# frozen_string_literal: true

require 'webmock'

# Block real outbound HTTP from the test process for the new end-to-end specs
# (system + request) so a stray AzureService call that slips past the DI stub
# can't reach the network. Scoped via around hooks so the rest of the suite
# (e.g. existing controller specs) keeps its current behaviour. localhost stays
# open for the Capybara/Selenium app server and chromedriver.
RSpec.configure do |config|
  %i[system request].each do |spec_type|
    config.around(:each, type: spec_type) do |example|
      # `require 'webmock'` alone does not hook the HTTP adapters: without
      # enable! the disable_net_connect! below blocks nothing.
      WebMock.enable!
      WebMock.disable_net_connect!(allow_localhost: true)
      example.run
    ensure
      WebMock.allow_net_connect!
      WebMock.reset!
      WebMock.disable!
    end
  end
end
