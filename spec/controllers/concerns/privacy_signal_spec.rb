# frozen_string_literal: true

require 'rails_helper'

# The one place that reads the two privacy headers (S2F-170), on a controller
# of its own. What the answer switches off is in
# spec/requests/analytics_signal_spec.rb.
RSpec.describe PrivacySignal, type: :controller do
  controller(ActionController::Base) do
    before_action { response.headers['Vary'] = params[:vary] if params[:vary] }
    include PrivacySignal

    def index
      render inline: '<%= privacy_signal? %>' # rubocop:disable Rails/RenderInline -- proves views can call it
    end

    def show
      render plain: privacy_signal?.inspect
    end
  end

  def answer_with(headers)
    request.headers.merge!(headers)
    get :show, params: { id: 1 }
    response.body
  end

  %w[DNT Sec-GPC].each do |header|
    it "is true for #{header}: 1" do
      expect(answer_with(header => '1')).to eq('true')
    end

    it "is true for #{header}: 1 when the other header is off" do
      other = (%w[DNT Sec-GPC] - [header]).first
      expect(answer_with(header => '1', other => '0')).to eq('true')
    end
  end

  it 'is false without the headers, and for 0' do
    expect(answer_with({})).to eq('false')
    expect(answer_with('DNT' => '0', 'Sec-GPC' => '0')).to eq('false')
  end

  it 'is false for an empty or unknown value' do
    expect(answer_with('DNT' => '', 'Sec-GPC' => 'unspecified')).to eq('false')
  end

  it 'answers views too' do
    request.headers['DNT'] = '1'
    get :index
    expect(response.body).to eq('true')
  end

  it 'names both headers in Vary, after any the response already has' do
    get :show, params: { id: 1 }
    expect(response.headers['Vary']).to start_with('DNT, Sec-GPC')

    get :show, params: { id: 1, vary: 'Accept-Encoding' }
    expect(response.headers['Vary']).to start_with('Accept-Encoding, DNT, Sec-GPC')
  end

  it 'is not an action of the controllers that include it' do
    expect(ApplicationController.new.public_methods).not_to include(:privacy_signal?)
    expect(ApplicationController.private_method_defined?(:privacy_signal?)).to be(true)
  end
end
