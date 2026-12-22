# frozen_string_literal: true

require 'rails_helper'

# A browser that sends Do Not Track or Global Privacy Control loads no
# analytics (S2F-170; the privacy policy says so). The tags render in
# production only, so it is stubbed, as in font_loading_spec.rb. Stored copies
# are in public_pages_http_cache_spec.rb.
RSpec.describe 'Analytics and the privacy signals', type: :request do
  before { allow(Rails.env).to receive(:production?).and_return(true) }

  signed_out_pages = {
    'the landing page' => [-> { root_path }, :ok],
    'a public page' => [-> { faq_path }, :ok],
    'the public 404 page' => [-> { public_spot_path('no-such-spot') }, :not_found],
    'sign-in' => [-> { new_user_session_path }, :ok]
  }.freeze

  # Yields the page name after each GET, signed-out pages first.
  def each_page(pages, headers)
    pages.each do |name, (path, status)|
      get(instance_exec(&path), headers:)
      expect(response).to have_http_status(status), "#{name} answered #{response.status}"
      yield name
    end

    sign_in create(:user)
    get(catches_path, headers:)
    expect(response).to have_http_status(:ok)
    yield 'a signed-in page'
  end

  describe 'Google Analytics' do
    before { allow_any_instance_of(SeoHelper).to receive(:ga_measurement_id).and_return('G-TEST') }

    %w[DNT Sec-GPC].each do |header|
      it "loads no Google Analytics with #{header}: 1" do
        each_page(signed_out_pages, { header => '1' }) do |name|
          expect(response.body).not_to match(/googletagmanager\.com|gtag|G-TEST/), "#{name} loads Google Analytics"
        end
      end
    end

    it 'loads analytics when the headers are present but off' do
      each_page(signed_out_pages, { 'DNT' => '0', 'Sec-GPC' => '0' }) do |name|
        expect(response.body).to include('https://www.googletagmanager.com/gtag/js?id=G-TEST', "gtag('config', 'G-TEST')"),
                                 "#{name} lost Google Analytics"
      end
    end
  end

  describe 'Plausible' do
    before do
      allow_any_instance_of(SeoHelper).to receive_messages(ga_measurement_id: nil, plausible_domain: 'example.test')
    end

    %w[DNT Sec-GPC].each do |header|
      it "loads no Plausible with #{header}: 1" do
        each_page(signed_out_pages, { header => '1' }) do |name|
          expect(response.body).not_to include('plausible.io'), "#{name} loads Plausible"
        end
      end
    end

    it 'loads Plausible when the headers are present but off' do
      each_page(signed_out_pages, { 'DNT' => '0', 'Sec-GPC' => '0' }) do |name|
        expect(response.body).to include('https://plausible.io/js/script.js'), "#{name} lost Plausible"
      end
    end
  end
end
