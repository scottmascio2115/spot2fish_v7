# frozen_string_literal: true

# Stub the external Azure OpenAI service at the DI boundary (same pattern as
# spec/controllers/ai_controller_spec.rb) so no system/request spec ever makes a
# real HTTP call. Both `generate_text` and `lat_long_to_address` are stubbed.
RSpec.configure do |config|
  config.before(:each, type: :system) do
    azure = instance_double(
      AzureService,
      generate_text: 'Stubbed Skipper answer about where the redfish bite.',
      lat_long_to_address: { 'address' => '123 Test Rd, Testville' }
    )
    allow(AzureService).to receive(:new).and_return(azure)
  end
end
