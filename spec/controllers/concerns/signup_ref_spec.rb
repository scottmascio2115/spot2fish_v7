# frozen_string_literal: true

require 'rails_helper'

# The two calls other pages use (S2F-160, I-075), on a controller of their own.
# The sign-up flow itself is in spec/requests/signup_source_spec.rb.
RSpec.describe SignupRef, type: :controller do
  controller(ActionController::Base) do
    include SignupRef

    def index
      remember_signup_ref(params[:ref])
      head :no_content
    end

    def new
      render plain: signup_ref.inspect
    end

    def show
      render plain: take_signup_ref.inspect
    end
  end

  it 'remembers a known word, and the last known word wins' do
    stub_const('User::SIGNUP_SOURCES', %w[catch_share other_page])

    get :index, params: { ref: 'catch_share' }
    expect(session[:signup_ref]).to eq('catch_share')

    get :index, params: { ref: 'other_page' }
    expect(session[:signup_ref]).to eq('other_page')

    get :index
    expect(session[:signup_ref]).to eq('other_page')
  end

  it 'takes the word once' do
    session[:signup_ref] = 'catch_share'

    get :show, params: { id: 1 }
    expect(response.body).to eq('"catch_share"')
    expect(session.key?(:signup_ref)).to be(false)

    get :show, params: { id: 1 }
    expect(response.body).to eq('nil')
  end

  it 'takes nothing, and clears it, when the word is not one this release knows' do
    session[:signup_ref] = 'retired_word'

    get :show, params: { id: 1 }

    expect(response.body).to eq('nil')
    expect(session.key?(:signup_ref)).to be(false)
  end

  %w[DNT Sec-GPC].each do |header|
    it "remembers nothing from a request with #{header}: 1" do
      request.headers[header] = '1'

      get :index, params: { ref: 'catch_share' }

      expect(session[:signup_ref]).to be_nil
    end

    it "forgets a remembered word on a request with #{header}: 1" do
      request.headers[header] = '1'

      session[:signup_ref] = 'catch_share'
      get :index
      expect(session.key?(:signup_ref)).to be(false)

      session[:signup_ref] = 'catch_share'
      get :new
      expect(response.body).to eq('nil')
      expect(session.key?(:signup_ref)).to be(false)

      session[:signup_ref] = 'catch_share'
      get :show, params: { id: 1 }
      expect(response.body).to eq('nil')
      expect(session.key?(:signup_ref)).to be(false)
    end

    it "keeps a remembered word on a request with #{header}: 0" do
      session[:signup_ref] = 'catch_share'
      request.headers[header] = '0'

      get :index
      get :new

      expect(response.body).to eq('"catch_share"')
      expect(session[:signup_ref]).to eq('catch_share')
    end
  end
end
