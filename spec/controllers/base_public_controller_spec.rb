# frozen_string_literal: true

require 'rails_helper'

# The validator every public page shares, on an action of its own. The pages
# themselves are in spec/requests/public_pages_http_cache_spec.rb.
RSpec.describe BasePublicController, type: :controller do
  controller(described_class) do
    def index
      fresh_when(etag: 'the action itself')
      head :ok unless performed?
    end
  end

  around do |example|
    original = described_class.http_caching_enabled
    example.run
  ensure
    described_class.http_caching_enabled = original
  end

  def etag(headers = {})
    request.headers.merge!(headers)
    get :index
    response.headers['ETag'].tap { headers.each_key { |name| request.headers[name] = nil } }
  end

  it 'gives a browser with a privacy signal another validator while HTTP caching is on' do
    described_class.http_caching_enabled = true

    expect(etag('DNT' => '1')).not_to eq(etag)
    expect(etag('Sec-GPC' => '1')).to eq(etag('DNT' => '1'))
  end

  it "keeps the validator to the action's own data while HTTP caching is off" do
    described_class.http_caching_enabled = false

    expect(etag).to be_present
    expect(etag('DNT' => '1')).to eq(etag)
  end
end
