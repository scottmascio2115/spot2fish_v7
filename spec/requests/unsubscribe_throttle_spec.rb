# frozen_string_literal: true

require 'rails_helper'

# The unsubscribe form needs no account, so it is rate limited per IP: without
# a cap a script could opt out address after address, or fill the prospects
# table with rows for addresses nobody typed in good faith.
RSpec.describe 'Unsubscribe rate limiting', type: :request do
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
    Rack::Attack.cache.store = original
  end

  it 'lets 10 submissions from one IP through, then 429s the 11th without touching anything' do
    10.times do |i|
      post email_path, params: { email: "stranger-#{i}@example.com" }
      expect(response).not_to have_http_status(:too_many_requests)
    end
    member = create(:user, email: 'member@example.com', email_enrolled: true)

    expect { post email_path, params: { email: member.email } }.not_to change(EmailProspect, :count)

    expect(response).to have_http_status(:too_many_requests)
    expect(request.env['rack.attack.matched']).to eq('unsubscribes/ip')
    expect(member.reload.email_enrolled).to be(true)
  end

  %w[.html .json /].each do |suffix|
    it "counts #{suffix.inspect}-suffixed submissions against the same limit" do
      10.times { |i| post "#{email_path}#{suffix}", params: { email: "stranger-#{i}@example.com" } }

      post email_path, params: { email: 'one-more@example.com' }

      expect(response).to have_http_status(:too_many_requests)
      expect(request.env['rack.attack.matched']).to eq('unsubscribes/ip')
    end
  end

  it 'counts each IP separately' do
    10.times { |i| post email_path, params: { email: "stranger-#{i}@example.com" } }

    post email_path, params: { email: 'someone@example.com' }, headers: { 'REMOTE_ADDR' => '203.0.113.50' }

    expect(response).not_to have_http_status(:too_many_requests)
  end

  it 'does not throttle opening the form' do
    12.times { get email_enroll_path }

    expect(response).to have_http_status(:ok)
  end
end
