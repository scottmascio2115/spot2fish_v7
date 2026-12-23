# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'User registration COPPA age gate', type: :request do
  def sign_up_params(birthdate:)
    {
      user: {
        email: 'angler@example.com',
        password: 'password',
        password_confirmation: 'password',
        agreed_to_terms: '1',
        birthdate: birthdate
      }
    }
  end

  it 'creates an account for an applicant who meets the minimum age' do
    expect do
      post user_registration_path, params: sign_up_params(birthdate: 20.years.ago.to_date.to_s)
    end.to change(User, :count).by(1)
  end

  it 'turns away an under-13 applicant without creating a user' do
    expect do
      post user_registration_path, params: sign_up_params(birthdate: 10.years.ago.to_date.to_s)
    end.not_to change(User, :count)

    expect(response).to redirect_to(root_path)
    expect(User.find_by(email: 'angler@example.com')).to be_nil
  end

  it 'renders the landing page inline with errors when sign-up is invalid' do
    params = sign_up_params(birthdate: 20.years.ago.to_date.to_s)
    params[:user][:password_confirmation] = 'different'

    expect do
      post user_registration_path, params: params
    end.not_to change(User, :count)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('match Password')
    # The landing page (not the standalone Devise form) was rendered.
    expect(response.body).to include('data-controller="auth-toggle"')
  end

  it 'rejects a submission that trips the honeypot without creating a user' do
    params = sign_up_params(birthdate: 20.years.ago.to_date.to_s)
    params[:subtitle] = 'gotcha, bot'

    expect do
      post user_registration_path, params: params
    end.not_to change(User, :count)
  end

  it 'rejects sign-up when Turnstile verification fails' do
    allow(TurnstileVerifier).to receive(:verify).and_return(false)

    expect do
      post user_registration_path, params: sign_up_params(birthdate: 20.years.ago.to_date.to_s)
    end.not_to change(User, :count)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('verification challenge')
  end

  it 'creates an unconfirmed account that cannot be used until email is verified' do
    post user_registration_path, params: sign_up_params(birthdate: 20.years.ago.to_date.to_s)

    new_user = User.find_by(email: 'angler@example.com')
    expect(new_user).to be_present
    expect(new_user).not_to be_confirmed
  end

  it 'emails confirmation instructions with a tokenized link on signup' do
    ActionMailer::Base.deliveries.clear

    post user_registration_path, params: sign_up_params(birthdate: 20.years.ago.to_date.to_s)

    mail = ActionMailer::Base.deliveries.last
    expect(mail).to be_present
    expect(mail.subject).to eq('Confirmation instructions')
    expect(mail.from).to eq(['scott@spot2fish.com'])
    expect(mail.to).to eq(['angler@example.com'])
    expect(mail.body.encoded).to match(%r{/users/confirmation\?confirmation_token=[\w-]})
  end

  it 'keeps the sign-up request flat as official accounts grow' do
    signups = 0
    batches = [2, 4] # 2 official accounts, then 6
    grow = -> { batches.shift.times { create(:user, :official) } }

    expect_flat_query_count(grow: grow) do
      signups += 1
      params = sign_up_params(birthdate: 20.years.ago.to_date.to_s)
      params[:user][:email] = "angler#{signups}@example.com"
      post user_registration_path, params: params
    end

    expect(User.official.count).to eq(6)
    expect(User.where(email: %w[angler1@example.com angler2@example.com angler3@example.com]).count).to eq(3)
  end

  it 'enqueues ConnectNewAnglerJob for the new angler instead of following inline' do
    create(:user, :founder)
    create(:user, :official)

    post user_registration_path, params: sign_up_params(birthdate: 20.years.ago.to_date.to_s)

    new_user = User.find_by!(email: 'angler@example.com')
    expect(ConnectNewAnglerJob).to have_been_enqueued.with(new_user.id).exactly(:once)
    expect(new_user.following).to be_empty
    expect(new_user.followers).to be_empty
  end

  it 'auto-follows the official accounts so a new angler has a populated feed' do
    official_a = create(:user, :official)
    official_b = create(:user, :official)
    create(:user) # non-official account should not be auto-followed

    post user_registration_path, params: sign_up_params(birthdate: 20.years.ago.to_date.to_s)
    perform_enqueued_jobs

    new_user = User.find_by(email: 'angler@example.com')
    expect(new_user.following).to contain_exactly(official_a, official_b)
  end

  it 'makes the founder the first account to follow a new angler' do
    founder = create(:user, :founder)

    post user_registration_path, params: sign_up_params(birthdate: 20.years.ago.to_date.to_s)
    perform_enqueued_jobs

    new_user = User.find_by(email: 'angler@example.com')
    expect(founder.following?(new_user)).to be(true) # founder follows the newcomer
    expect(new_user.following?(founder)).to be(true) # newcomer follows back (founder is official)
  end

  it 'connects a new angler who signs up from the iOS app the same way' do
    founder = create(:user, :founder)
    guide = create(:user, :official)

    native_ua = 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone'
    post user_registration_path, params: sign_up_params(birthdate: 20.years.ago.to_date.to_s),
                                 headers: { 'User-Agent' => native_ua }

    new_user = User.find_by!(email: 'angler@example.com')
    expect(ConnectNewAnglerJob).to have_been_enqueued.with(new_user.id).exactly(:once)
    expect(new_user.following).to be_empty

    perform_enqueued_jobs

    expect(new_user.following).to contain_exactly(founder, guide)
    expect(founder.following?(new_user)).to be(true)
  end

  describe 'arriving at the sign-up page from a shared catch link' do
    let(:birthdate) { 20.years.ago.to_date.to_s }

    before { get new_user_registration_path(ref: 'catch_share') }

    it 'stores the source, uses up the word and still welcomes the new angler' do
      create(:user, :founder)
      ActionMailer::Base.deliveries.clear

      expect do
        post user_registration_path, params: sign_up_params(birthdate: birthdate)
      end.to change(User, :count).by(1)

      new_user = User.find_by!(email: 'angler@example.com')
      expect(new_user.signup_source).to eq('catch_share')
      expect(session[:signup_ref]).to be_nil
      expect(ConnectNewAnglerJob).to have_been_enqueued.with(new_user.id).exactly(:once)
      expect(ActionMailer::Base.deliveries.last.to).to eq(['angler@example.com'])
    end

    it 'creates no account for an under-13 applicant and keeps the word' do
      expect do
        post user_registration_path, params: sign_up_params(birthdate: 10.years.ago.to_date.to_s)
      end.not_to change(User, :count)

      expect(response).to redirect_to(root_path)
      expect(session[:signup_ref]).to eq('catch_share')
    end

    it 'creates no account for an invalid form and keeps the word' do
      params = sign_up_params(birthdate: birthdate)
      params[:user][:password_confirmation] = 'different'

      expect { post user_registration_path, params: params }.not_to change(User, :count)

      expect(response.body).to include('match Password')
      expect(session[:signup_ref]).to eq('catch_share')
    end
  end

  # QA (S2F-125): the CAPTCHA end to end from the TURNSTILE_* variables alone,
  # with no stub of TurnstileVerifier.verify/secret_key/site_key. A renamed
  # variable must show up here as "widget gone, token-less sign-up let in".
  # S2F-139: a blank variable counts as unset and falls back to the credential.
  # The test environment's off switch (config.x.turnstile_disabled) is turned
  # off here so the real lookup decides.
  describe 'Turnstile driven by the TURNSTILE_* environment variables' do
    before do
      allow(Rails.configuration.x).to receive(:turnstile_disabled).and_return(false)
      allow(Rails.application.credentials).to receive(:dig).and_call_original
      allow(Rails.application.credentials).to receive(:dig).with(:turnstile, anything).and_return(nil)
      allow(ENV).to receive(:fetch).and_call_original
    end

    def stub_turnstile_env(secret:, site:)
      allow(ENV).to receive(:fetch).with('TURNSTILE_SECRET_KEY', nil).and_return(secret)
      allow(ENV).to receive(:fetch).with('TURNSTILE_SITE_KEY', nil).and_return(site)
    end

    def stub_turnstile_credentials(secret:, site:)
      allow(Rails.application.credentials).to receive(:dig).with(:turnstile, :secret_key).and_return(secret)
      allow(Rails.application.credentials).to receive(:dig).with(:turnstile, :site_key).and_return(site)
    end

    def sign_up(email, extra = {})
      params = sign_up_params(birthdate: 20.years.ago.to_date.to_s)
      params[:user][:email] = email
      post user_registration_path, params: params.merge(extra)
    end

    it 'renders the widget with the env site key, refuses a token-less sign-up ' \
       'and sends the env secret to Cloudflare' do
      stub_turnstile_env(secret: 'test-env-secret', site: 'test-site-key')
      cloudflare_ok = instance_double(HTTParty::Response, success?: true, body: '{"success":true}')
      allow(TurnstileVerifier).to receive(:post).and_return(cloudflare_ok)

      get root_path
      widget = response.parsed_body.css('div.cf-turnstile')
      expect(widget.size).to be >= 1
      expect(widget.pluck('data-turnstile-sitekey-value').uniq).to eq(['test-site-key'])
      expect(response.body).to include('challenges.cloudflare.com/turnstile/v0/api.js')

      expect { sign_up('no-token@example.com') }.not_to change(User, :count)
      expect(response.body).to include('verification challenge')
      expect(TurnstileVerifier).not_to have_received(:post)

      expect { sign_up('with-token@example.com', 'cf-turnstile-response' => 'test-token') }
        .to change(User, :count).by(1)
      expect(TurnstileVerifier).to have_received(:post).with(
        TurnstileVerifier::VERIFY_URL,
        hash_including(body: hash_including(secret: 'test-env-secret', response: 'test-token'))
      )
    end

    it 'with both variables blank, falls back to the credential keys and enforces the CAPTCHA' do
      stub_turnstile_env(secret: '', site: '')
      stub_turnstile_credentials(secret: 'test-credential-secret', site: 'test-credential-site-key')
      cloudflare_ok = instance_double(HTTParty::Response, success?: true, body: '{"success":true}')
      allow(TurnstileVerifier).to receive(:post).and_return(cloudflare_ok)

      get root_path
      widget = response.parsed_body.css('div.cf-turnstile')
      expect(widget.size).to be >= 1
      expect(widget.pluck('data-turnstile-sitekey-value').uniq).to eq(['test-credential-site-key'])
      expect(response.body).to include('challenges.cloudflare.com/turnstile/v0/api.js')

      expect { sign_up('blank-no-token@example.com') }.not_to change(User, :count)
      expect(response.body).to include('verification challenge')
      expect(TurnstileVerifier).not_to have_received(:post)

      expect { sign_up('blank-with-token@example.com', 'cf-turnstile-response' => 'test-token') }
        .to change(User, :count).by(1)
      expect(TurnstileVerifier).to have_received(:post).with(
        TurnstileVerifier::VERIFY_URL,
        hash_including(body: hash_including(secret: 'test-credential-secret', response: 'test-token'))
      )
    end

    it 'with variables and credentials all blank, renders no widget and lets a token-less sign-up through' do
      stub_turnstile_env(secret: '', site: '')
      stub_turnstile_credentials(secret: nil, site: '')
      allow(TurnstileVerifier).to receive(:post)

      get root_path
      expect(response.parsed_body.css('div.cf-turnstile')).to be_empty
      expect(response.body).not_to include('challenges.cloudflare.com/turnstile/v0/api.js')

      expect { sign_up('blank-env@example.com') }.to change(User, :count).by(1)
      expect(TurnstileVerifier).not_to have_received(:post)
    end

    it 'with config.x.turnstile_disabled set, renders no widget whatever the keys' do
      allow(Rails.configuration.x).to receive(:turnstile_disabled).and_return(true)
      stub_turnstile_env(secret: 'test-env-secret', site: 'test-site-key')
      stub_turnstile_credentials(secret: 'test-credential-secret', site: 'test-credential-site-key')
      allow(TurnstileVerifier).to receive(:post)

      get root_path
      expect(response.parsed_body.css('div.cf-turnstile')).to be_empty
      expect(response.body).not_to include('challenges.cloudflare.com/turnstile/v0/api.js')

      expect { sign_up('switch-off@example.com') }.to change(User, :count).by(1)
      expect(TurnstileVerifier).not_to have_received(:post)
    end
  end
end
