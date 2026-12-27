# frozen_string_literal: true

require 'rails_helper'

# Where a new angler came from (S2F-163): one known word, carried from
# ?ref= to the account in the session.
RSpec.describe 'Sign-up source', type: :request do
  def sign_up(email: 'angler@example.com', headers: {}, **extra)
    post user_registration_path, headers: headers, params: {
      user: { email: email, password: 'password', password_confirmation: 'password',
              agreed_to_terms: '1', birthdate: '1990-01-15', **extra }
    }
  end

  def angler(email = 'angler@example.com')
    User.find_by!(email: email)
  end

  describe 'a known ref' do
    it 'records catch_share from the landing page' do
      get root_path(ref: 'catch_share')
      expect(response).to have_http_status(:ok)
      sign_up

      expect(angler.signup_source).to eq('catch_share')
    end

    it 'records catch_share from the sign-up page' do
      get new_user_registration_path(ref: 'catch_share')
      expect(response).to have_http_status(:ok)
      sign_up

      expect(angler.signup_source).to eq('catch_share')
    end

    it 'survives a refused first attempt and other pages' do
      get root_path(ref: 'catch_share')
      get new_user_session_path
      get privacy_policy_path
      get root_path

      expect { sign_up(password_confirmation: 'different') }.not_to change(User, :count)
      expect(response.body).to include('match Password')
      sign_up

      expect(angler.signup_source).to eq('catch_share')
    end

    it 'survives an attempt refused by the verification challenge' do
      get root_path(ref: 'catch_share')
      allow(TurnstileVerifier).to receive(:verify).and_return(false, true)

      expect { sign_up }.not_to change(User, :count)
      sign_up

      expect(angler.signup_source).to eq('catch_share')
    end

    it 'is not lost when an unknown ref follows it' do
      get root_path(ref: 'catch_share')
      get root_path(ref: 'newsletter')
      sign_up

      expect(angler.signup_source).to eq('catch_share')
    end
  end

  describe 'a missing, unknown or malformed ref' do
    let(:io) { StringIO.new }

    # Production's log pipeline, as in structured_log_spec.rb.
    around do |example|
      sink = StructuredLog.logger(io)
      sink.level = Logger::INFO
      Rails.logger.broadcast_to(sink)
      StructuredLog.install!
      example.run
    ensure
      StructuredLog::RequestSubscriber.detach_from(:action_controller)
      ActionController::LogSubscriber.attach_to(:action_controller)
      ActionView::LogSubscriber.attach_to(:action_view)
      Rails.logger.stop_broadcasting_to(sink)
    end

    before do
      allow_any_instance_of(Rails::Rack::Logger).to receive(:started_request_message) do |_logger, request|
        StructuredLog.started_entry(request)
      end
    end

    it 'stores nothing for a missing, unknown or malformed ref' do
      junk = 'zqxjunk'
      refs = [nil, '', junk, 'CATCH_SHARE', 'catch_share ', "#{junk}\u0000", junk * 500,
              ['catch_share'], [junk], { 'catch_share' => junk }, { junk => 'catch_share' }]

      %i[root_path new_user_registration_path].product(refs).each_with_index do |(page, ref), index|
        reset!
        get public_send(page), params: { ref: ref }.compact
        expect(response).to have_http_status(:ok), "#{page} with #{ref.inspect.first(40)}: #{response.status}"
        expect(session[:signup_ref]).to be_nil
        expect(session.to_hash.to_s).not_to include(junk)

        sign_up(email: "angler#{index}@example.com")
        expect(angler("angler#{index}@example.com").signup_source).to be_nil
      end

      expect(io.string).to include('home#index', 'users/registrations#new')
      expect(io.string).not_to include(junk)
    end
  end

  describe 'anything else' do
    it 'stores nothing when the browser sends Do Not Track or Global Privacy Control' do
      %w[DNT Sec-GPC].product(%i[root_path new_user_registration_path]).each_with_index do |(header, page), index|
        reset!
        get public_send(page, ref: 'catch_share'), headers: { header => '1' }
        expect(response).to have_http_status(:ok)
        expect(session[:signup_ref]).to be_nil

        sign_up(email: "angler#{index}@example.com")
        expect(angler("angler#{index}@example.com").signup_source).to be_nil
      end
    end

    it 'records the ref when the privacy headers are present but off' do
      off = { 'DNT' => '0', 'Sec-GPC' => '0' }
      get root_path(ref: 'catch_share'), headers: off
      sign_up(headers: off)

      expect(angler.signup_source).to eq('catch_share')
    end

    # S2F-168: the signal counts on every request that reads or sets the word,
    # not only on the one that brings it.
    it 'stores nothing when the sign-up itself sends Do Not Track or Global Privacy Control' do
      %w[DNT Sec-GPC].each_with_index do |header, index|
        reset!
        get root_path(ref: 'catch_share')
        expect(session[:signup_ref]).to eq('catch_share')

        email = "angler#{index}@example.com"
        expect { sign_up(email: email, headers: { header => '1' }) }.to change(User, :count).by(1)
        expect(angler(email).signup_source).to be_nil, "#{header}: 1 stored the word"
        expect(session[:signup_ref]).to be_nil
      end
    end

    it 'forgets the word after a refused attempt with the signal on' do
      %w[DNT Sec-GPC].each_with_index do |header, index|
        reset!
        get root_path(ref: 'catch_share')
        email = "angler#{index}@example.com"
        expect { sign_up(email: email, headers: { header => '1' }, password_confirmation: 'different') }
          .not_to change(User, :count)
        sign_up(email: email)

        expect(angler(email).signup_source).to be_nil, "#{header}: 1 left the word behind"
      end
    end

    it 'forgets the word when a later visit sends the signal' do
      %w[DNT Sec-GPC].product(%i[root_path new_user_registration_path]).each_with_index do |(header, page), index|
        reset!
        get root_path(ref: 'catch_share')
        get public_send(page), headers: { header => '1' }
        expect(response).to have_http_status(:ok)
        sign_up(email: "angler#{index}@example.com")

        expect(angler("angler#{index}@example.com").signup_source).to be_nil, "#{header}: 1 on #{page} kept the word"
      end
    end

    it 'signs the angler up without a source when the session holds a word this release does not know' do
      # A rollback, or a retired word: the session outlives the release that wrote it.
      stub_const('User::SIGNUP_SOURCES', %w[catch_share retired_word])
      get root_path(ref: 'retired_word')
      expect(session[:signup_ref]).to eq('retired_word')
      stub_const('User::SIGNUP_SOURCES', %w[catch_share])

      sign_up

      expect(angler.signup_source).to be_nil
    end
  end

  describe 'forms' do
    it 'ignores signup_source in params' do
      sign_up(signup_source: 'catch_share')
      expect(angler.signup_source).to be_nil

      member = create(:user, password: 'password', password_confirmation: 'password')
      sign_in member
      put user_registration_path, params: {
        user: { email: member.email, current_password: 'password', signup_source: 'catch_share' }
      }
      expect(response).to have_http_status(:see_other)
      expect(member.reload.signup_source).to be_nil

      patch my_profile_path, params: { user: { display_name: 'Reel Deal', signup_source: 'catch_share' } }
      expect(member.reload).to have_attributes(display_name: 'Reel Deal', signup_source: nil)
    end

    it 'keeps the source of an account through its own edits' do
      member = create(:user, signup_source: 'catch_share')
      sign_in member
      patch my_profile_path, params: { user: { display_name: 'Reel Deal', signup_source: '' } }

      expect(member.reload).to have_attributes(display_name: 'Reel Deal', signup_source: 'catch_share')
    end

    it 'is used once' do
      get root_path(ref: 'catch_share')
      sign_up(email: 'first@example.com')
      expect(session[:signup_ref]).to be_nil
      sign_up(email: 'second@example.com')

      expect(angler('first@example.com').signup_source).to eq('catch_share')
      expect(angler('second@example.com').signup_source).to be_nil
    end
  end

  # QA: refusals and sources the examples above do not reach.
  describe 'other ways a first attempt is refused' do
    before { get root_path(ref: 'catch_share') }

    it 'survives an email address that is already taken' do
      create(:user, email: 'taken@example.com')
      expect { sign_up(email: 'taken@example.com') }.not_to change(User, :count)
      sign_up

      expect(angler.signup_source).to eq('catch_share')
      expect(angler('taken@example.com').signup_source).to be_nil
    end

    it 'survives the age gate' do
      expect { sign_up(birthdate: 5.years.ago.to_date.iso8601) }.not_to change(User, :count)
      expect(response).to redirect_to(root_path)
      sign_up

      expect(angler.signup_source).to eq('catch_share')
    end

    it 'survives a refused attempt in the native app' do
      native = { 'User-Agent' => 'Mozilla/5.0 (iPhone) Turbo Native iOS' }
      expect { sign_up(headers: native, password_confirmation: 'different') }.not_to change(User, :count)
      expect(response).to have_http_status(:unprocessable_content)
      sign_up(headers: native)

      expect(angler.signup_source).to eq('catch_share')
    end
  end

  describe 'a source sent with the form itself' do
    it 'ignores ref, signup_ref and signup_source outside the user params' do
      post user_registration_path(ref: 'catch_share'), params: {
        ref: 'catch_share', signup_ref: 'catch_share', signup_source: 'catch_share',
        user: { email: 'angler@example.com', password: 'password', password_confirmation: 'password',
                agreed_to_terms: '1', birthdate: '1990-01-15', signup_ref: 'catch_share' }
      }

      expect(angler.signup_source).to be_nil
    end

    it 'keeps the remembered word when the form sends another' do
      get root_path(ref: 'catch_share')
      sign_up(signup_source: 'admin')

      expect(angler.signup_source).to eq('catch_share')
    end
  end
end
