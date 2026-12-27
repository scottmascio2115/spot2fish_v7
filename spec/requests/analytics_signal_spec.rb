# frozen_string_literal: true

require 'rails_helper'

# A browser that sends Do Not Track or Global Privacy Control loads no
# analytics (S2F-170; the privacy policy says so). The tags render in
# production only, so it is stubbed, as in font_loading_spec.rb. The publicly
# cached pages' stored copies are in public_pages_http_cache_spec.rb.
RSpec.describe 'Analytics and the privacy signals', type: :request do
  before { allow(Rails.env).to receive(:production?).and_return(true) }

  # Yields each page's name after getting it, the signed-out pages first.
  def each_page(headers)
    { 'the landing page' => root_path, 'a public page' => faq_path,
      'the public 404 page' => public_spot_path('no-such-spot'), 'sign-in' => new_user_session_path,
      'a signed-in page' => catches_path }.each do |name, path|
      sign_in create(:user) if name == 'a signed-in page'
      get(path, headers:)

      expect(response).to have_http_status(name == 'the public 404 page' ? :not_found : :ok), name
      yield name
    end
  end

  # Back may reuse a stored copy without asking the server, even one sent as
  # "private, revalidate": only Vary stops it when the signal has changed since.
  describe 'a copy the browser stored' do
    def vary
      response.headers['Vary'].to_s.split(/,\s*/)
    end

    it 'names both headers in Vary on every page that can render analytics' do
      [{}, { 'DNT' => '1' }, { 'Sec-GPC' => '1' }].each do |headers|
        each_page(headers) do |name|
          expect(vary).to include('DNT', 'Sec-GPC'), "#{name} with #{headers}: Vary is #{vary}"
          expect(vary).to eq(vary.uniq)
        end
        sign_out :user
      end

      get terms_and_conditions_path
      expect(vary).to include('DNT', 'Sec-GPC')
    end

    it 'names them when a refused form is shown again' do
      post user_session_path, params: { user: { email: 'nobody@example.test', password: 'wrong-password' } }
      follow_redirect! if response.redirect?
      expect(response.body).to include('user[password]')
      expect(vary).to include('DNT', 'Sec-GPC')

      post user_registration_path, params: { user: { email: 'not-an-address', password: 'x' } }
      follow_redirect! if response.redirect?
      expect(response.body).to include('user[password]')
      expect(vary).to include('DNT', 'Sec-GPC')
    end

    it 'names them on a 304 of a page that is not publicly cached' do
      get terms_and_conditions_path
      get terms_and_conditions_path, headers: { 'If-None-Match' => response.headers['ETag'] }

      expect(response).to have_http_status(:not_modified)
      expect(vary).to include('DNT', 'Sec-GPC')
    end
  end

  describe 'Google Analytics' do
    before { allow_any_instance_of(SeoHelper).to receive(:ga_measurement_id).and_return('G-TEST') }

    %w[DNT Sec-GPC].each do |header|
      it "loads no Google Analytics with #{header}: 1" do
        each_page({ header => '1' }) do |name|
          expect(response.body).not_to match(/googletagmanager\.com|gtag|G-TEST/), "#{name} loads Google Analytics"
        end
      end
    end

    it 'loads analytics when the headers are present but off' do
      each_page({ 'DNT' => '0', 'Sec-GPC' => '0' }) do |name|
        expect(response.body).to include('https://www.googletagmanager.com/gtag/js?id=G-TEST',
                                         "gtag('config', 'G-TEST')"), "#{name} lost Google Analytics"
      end
    end
  end

  describe 'Plausible' do
    before do
      allow_any_instance_of(SeoHelper).to receive_messages(ga_measurement_id: nil, plausible_domain: 'example.test')
    end

    %w[DNT Sec-GPC].each do |header|
      it "loads no Plausible with #{header}: 1" do
        each_page({ header => '1' }) do |name|
          expect(response.body).not_to include('plausible.io'), "#{name} loads Plausible"
        end
      end
    end

    it 'loads Plausible when the headers are present but off' do
      each_page({ 'DNT' => '0', 'Sec-GPC' => '0' }) do |name|
        expect(response.body).to include('https://plausible.io/js/script.js'), "#{name} lost Plausible"
      end
    end
  end
end
