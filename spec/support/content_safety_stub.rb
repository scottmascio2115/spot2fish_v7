# frozen_string_literal: true

require 'webmock'

# Azure AI Content Safety faked at the HTTP level (WebMock), for specs that run
# the real ContentModerationService. Include the module, then:
#
#   use_content_safety_stub            # credentials + WebMock on, for the example
#   stub_content_safety_limits(log)    # Azure as it behaves: a JPEG of at most
#                                      # 2048 px under 4 MB gets a verdict,
#                                      # anything else a 400
#
# Every request is appended to `log`, so a spec can count the paid calls.
module ContentSafetyStub
  include WebMock::API

  ENDPOINT = 'https://content-safety.example.test'
  ANALYZE_URL = %r{\A#{Regexp.escape(ENDPOINT)}/contentsafety/image:analyze}

  # Points the service at the fake endpoint and switches WebMock on for this
  # example only (it is restored by the around hook below).
  def use_content_safety_stub
    allow(ENV).to receive(:fetch).and_call_original
    { 'content_safety_url' => ENDPOINT, 'content_safety_api_key' => 'test-key',
      'content_safety_threshold' => nil }.each do |key, value|
      allow(ENV).to receive(:fetch).with(key, nil).and_return(value)
    end
  end

  def stub_content_safety_limits(log = [])
    stub_request(:post, ANALYZE_URL).to_return do |request|
      log << request
      image = Base64.strict_decode64(JSON.parse(request.body).dig('image', 'content'))
      azure_would_accept?(image) ? content_safety_verdict : content_safety_refusal
    end
  end

  def azure_would_accept?(image)
    TestImages.jpeg?(image) && image.bytesize < 4.megabytes && TestImages.dimensions(image).max <= 2048
  end

  def content_safety_verdict
    { status: 200, body: { categoriesAnalysis: [{ category: 'Sexual', severity: 0 }] }.to_json }
  end

  def content_safety_refusal
    { status: 400, body: { error: { code: 'InvalidRequestBody', message: 'Image is not valid.' } }.to_json }
  end
end

RSpec.configure do |config|
  config.include ContentSafetyStub, :content_safety_stub

  config.around(:each, :content_safety_stub) do |example|
    WebMock.enable!
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.allow_net_connect!
    WebMock.reset!
    WebMock.disable!
  end
end
