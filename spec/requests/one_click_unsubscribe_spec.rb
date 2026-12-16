# frozen_string_literal: true

require 'rails_helper'

# The signed unsubscribe page: /unsubscribe?token=<User#generate_token_for(:unsubscribe)>&type=<type>.
# GET only shows what will stop (mail scanners prefetch links); the POST is the
# one-click request a mail provider sends (RFC 8058): no session, no CSRF
# token, body "List-Unsubscribe=One-Click". The signed token is the credential.
RSpec.describe 'One-click unsubscribe', type: :request do
  let(:user) { create(:user, email: 'unsub.subject@example.com', email_enrolled: true) }
  let(:other) { create(:user, email_enrolled: true) }
  let(:token) { user.generate_token_for(:unsubscribe) }
  let(:one_click) { { 'List-Unsubscribe' => 'One-Click' } }

  def preferences(member)
    member.reload.slice(:email_enrolled, :email_opt_outs, :updated_at)
  end

  around do |example|
    original = ActionController::Base.allow_forgery_protection
    # Prove the POST works without a CSRF token, as production checks one.
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  describe 'GET /unsubscribe' do
    it 'GET shows the confirmation and does not change preferences' do
      before = [preferences(user), preferences(other)]

      get unsubscribe_path(token: token, type: 'winback')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('reminders about your saved spots and catches')
      expect(response.body).not_to include('all Spot2Fish emails')
      expect(response.body).not_to include(user.email)
      buttons = response.parsed_body.css('form[method="post"] button')
      expect(buttons.size).to eq(1)
      expect(buttons.sole['class'].split).to include('m3-btn', 'm3-btn--filled')
      form = response.parsed_body.at_css('form[method="post"]')
      expect(form['action']).to eq(unsubscribe_path(token: token, type: 'winback'))
      expect(response.headers['Referrer-Policy']).to eq('no-referrer')

      get unsubscribe_path(token: token)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('all Spot2Fish emails')
      expect(response.body).not_to include('reminders about your saved spots and catches')
      expect([preferences(user), preferences(other)]).to eq(before)
    end

    it 'names all email for a type it does not know' do
      get unsubscribe_path(token: token, type: 'newsletter')

      expect(response.body).to include('all Spot2Fish emails')
    end

    it 'has a description for every email type' do
      EmailPreferences::TYPES.each do |type|
        get unsubscribe_path(token: token, type: type)

        expect(response.body).not_to include('all Spot2Fish emails')
      end
    end
  end

  # S2F-033: the link in the "your record was beaten" email.
  it 'a trophy_beaten link names the trophy notices and opts out of that type only' do
    user.update_columns(email_opt_outs: %w[winback])
    other # created before the requests

    get unsubscribe_path(token: token, type: 'trophy_beaten')

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('notices when another angler beats your trophy record')
    expect(response.body).not_to include('all Spot2Fish emails')
    expect(user.reload.email_opt_outs).to eq(%w[winback])

    post unsubscribe_path(token: token, type: 'trophy_beaten'), params: one_click

    expect(response).to have_http_status(:ok)
    user.reload
    expect(user.email_opt_outs).to eq(%w[winback trophy_beaten])
    expect(user.email_enrolled).to be(true)
    expect(user.email_type_enabled?(:trophy_beaten)).to be(false)
    expect(user.email_type_enabled?(:winback)).to be(false)
    expect(other.reload.email_opt_outs).to eq([])
  end

  # S2F-033 QA: "confirming" on the page is its own form, not the RFC 8058 body.
  it "a trophy_beaten link's own Unsubscribe button opts out of that type only" do
    user.update_columns(email_opt_outs: %w[winback])
    get unsubscribe_path(token: token, type: 'trophy_beaten')
    action = response.parsed_body.at_css('#unsubscribe form')['action']
    expect(Rack::Utils.parse_query(URI.parse(action).query)['type']).to eq('trophy_beaten')

    post action

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("You're unsubscribed")
    user.reload
    expect(user.email_opt_outs).to eq(%w[winback trophy_beaten])
    expect(user.email_enrolled).to be(true)
  end

  describe 'POST /unsubscribe' do
    it 'one-click POST with a type opts out of that type only' do
      post unsubscribe_path(token: token, type: 'winback'), params: one_click

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("You're unsubscribed")
      expect(response.headers['Referrer-Policy']).to eq('no-referrer')
      user.reload
      expect(user.email_opt_outs).to eq(%w[winback])
      expect(user.email_enrolled).to be(true)
      expect(other.reload.email_opt_outs).to eq([])
    end

    it 'is idempotent' do
      2.times { post unsubscribe_path(token: token, type: 'winback'), params: one_click }

      expect(response).to have_http_status(:ok)
      expect(user.reload.email_opt_outs).to eq(%w[winback])
    end

    it 'one-click POST without a known type opts out of all email' do
      second = create(:user, email_enrolled: true)
      other # created before the requests

      post unsubscribe_path(token: token), params: one_click
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("You're unsubscribed")
      expect(user.reload.email_enrolled).to be(false)
      expect(user.email_opt_outs).to eq([])

      post unsubscribe_path(token: second.generate_token_for(:unsubscribe), type: 'newsletter'), params: one_click
      expect(response).to have_http_status(:ok)
      expect(second.reload.email_enrolled).to be(false)
      expect(other.reload.email_enrolled).to be(true)
    end

    it "the page's button, submitted by Turbo, swaps the result into the page" do
      turbo = { 'Accept' => 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' }
      get unsubscribe_path(token: token, type: 'winback')
      expect(response.parsed_body.css('#unsubscribe form').size).to eq(1)

      post unsubscribe_path(token: token, type: 'winback'), headers: turbo

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      stream = Nokogiri::HTML5.fragment(response.body).at_css('turbo-stream[action="replace"][target="unsubscribe"]')
      expect(stream.at_css('template').inner_html).to include("You're unsubscribed",
                                                              'reminders about your saved spots and catches')
      expect(response.body).not_to include(token)
      expect(user.reload.email_opt_outs).to eq(%w[winback])

      post unsubscribe_path(token: token, type: 'winback'), params: one_click
      expect(response.media_type).to eq('text/html')
    end

    # Both flags pinned for the token's member in each example, so none
    # depends on the other flag's env default.
    def email_flags(winback:, trophy:)
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:winback_email, user).and_return(winback)
      allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, user).and_return(trophy)
    end

    def turbo_template(path)
      post path, headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' }
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      Nokogiri::HTML5.fragment(response.body).at_css('turbo-stream template')
    end

    it 'links to the email settings' do
      email_flags(winback: true, trophy: false)

      post unsubscribe_path(token: token, type: 'winback'), params: one_click

      link = response.parsed_body.at_css('#unsubscribe a[href="/me/edit"]')
      expect(link.text.strip).to eq('Manage email settings')
      expect(link['class'].to_s.split).to include('m3-btn', 'm3-btn--text')
      expect(link['class'].to_s.split).not_to include('m3-btn--filled')

      template = turbo_template(unsubscribe_path(token: token))
      expect(template.inner_html).to include('Manage email settings', 'href="/me/edit"')
    end

    it 'shows the settings link when only trophy_beaten_notice is on for the member' do
      email_flags(winback: false, trophy: true)

      post unsubscribe_path(token: token, type: 'trophy_beaten'), params: one_click

      expect(response).to have_http_status(:ok)
      link = response.parsed_body.at_css('#unsubscribe a[href="/me/edit"]')
      expect(link.text.strip).to eq('Manage email settings')
      expect(link['class'].to_s.split).to include('m3-btn', 'm3-btn--text')
      expect(link['href']).not_to include(token)

      template = turbo_template(unsubscribe_path(token: token, type: 'trophy_beaten'))
      expect(template.inner_html).to include("You're unsubscribed", 'Manage email settings', 'href="/me/edit"')
      expect(user.reload.email_opt_outs).to eq(%w[trophy_beaten])
    end

    it 'leaves out the settings link when no email switch flag is on for the member' do
      email_flags(winback: false, trophy: false)

      post unsubscribe_path(token: token, type: 'trophy_beaten'), params: one_click

      expect(response.body).to include("You're unsubscribed")
      expect(response.body).not_to include('Manage email settings')
      expect(response.parsed_body.at_css('#unsubscribe a[href="/me/edit"]')).to be_nil

      template = turbo_template(unsubscribe_path(token: token, type: 'winback'))
      expect(template.inner_html).to include("You're unsubscribed")
      expect(template.inner_html).not_to include('Manage email settings')
    end

    it 'checks the flags for the token member, not whoever is signed in' do
      email_flags(winback: false, trophy: false)
      signed_in = create(:user)
      allow(FeatureFlag).to receive(:enabled?).with(:winback_email, signed_in).and_return(true)
      allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, signed_in).and_return(true)
      sign_in signed_in

      post unsubscribe_path(token: token, type: 'winback'), params: one_click

      expect(response.body).to include("You're unsubscribed")
      expect(response.body).not_to include('Manage email settings')
    end

    # QA (S2F-045): the real flag stages, no FeatureFlag stub. Under
    # FEATURE_TROPHY_BEATEN_NOTICE=admins the link follows the token member's
    # admin bit, whoever is signed in.
    it 'follows the real trophy_beaten_notice=admins stage for the token member, with winback_email off' do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('FEATURE_WINBACK_EMAIL', anything).and_return('off')
      allow(ENV).to receive(:fetch).with('FEATURE_TROPHY_BEATEN_NOTICE', anything).and_return('admins')
      admin_member = create(:user, admin: true, email_enrolled: true)

      post unsubscribe_path(token: admin_member.generate_token_for(:unsubscribe), type: 'trophy_beaten'),
           params: one_click
      expect(response.parsed_body.at_css('#unsubscribe a[href="/me/edit"]')&.text&.strip).to eq('Manage email settings')

      sign_in admin_member
      post unsubscribe_path(token: token, type: 'trophy_beaten'), params: one_click
      expect(response.body).to include("You're unsubscribed")
      expect(response.body).not_to include('Manage email settings')
    end

    it 'renders the settings link exactly once when both email switch flags are on' do
      email_flags(winback: true, trophy: true)

      post unsubscribe_path(token: token), params: one_click

      expect(response.parsed_body.css('a[href="/me/edit"]').size).to eq(1)
      expect(user.reload.email_enrolled).to be(false)
    end

    # QA (S2F-045), criterion 4: one rule. For the same member, the
    # unsubscribe page offers the link exactly when /me/edit has an Emails switch.
    [[true, true], [true, false], [false, true], [false, false]].each do |winback, trophy|
      it "offers the link exactly when /me/edit has an email switch (winback #{winback}, trophy #{trophy})" do
        email_flags(winback: winback, trophy: trophy)

        post unsubscribe_path(token: token, type: 'winback'), params: one_click
        link_shown = response.parsed_body.at_css('#unsubscribe a[href="/me/edit"]').present?

        sign_in user
        get edit_my_profile_path
        switches = response.parsed_body.css('md-checkbox[name^="user[email_preferences]"]')
                           .map { |box| box['name'][/\[(\w+)\]\z/, 1] }

        expect(switches).to eq(EmailPreferences::TYPES.select.with_index { |_t, i| [winback, trophy][i] })
        expect(link_shown).to eq(winback || trophy)
      end
    end

    it 'works for a member whose record no longer passes validation' do
      user.update_column(:agreed_to_terms, false)

      post unsubscribe_path(token: token, type: 'winback'), params: one_click

      expect(user.reload.email_opt_outs).to eq(%w[winback])
    end
  end

  it 'rejects an invalid token without changing anyone' do
    other_purpose = [user.signed_id(purpose: :unsubscribe), user.signed_id, user.send(:set_reset_password_token)]
    invalid = [nil, '', "#{token}x", token[0..-3], token.sub(/.\z/) { |c| c == 'A' ? 'B' : 'A' }, *other_purpose]
    before = [preferences(user), preferences(other)]

    invalid.each do |bad|
      [[:get, {}], [:post, one_click]].each do |verb, params|
        send(verb, unsubscribe_path(token: bad, type: 'winback'), params: params)

        expect(response).to have_http_status(:not_found), "#{verb} #{bad.inspect}"
        expect(response.body).to include("This unsubscribe link isn't valid")
        expect(response.body).not_to include('<form')
      end
    end
    post '/unsubscribe?token[]=x', params: one_click
    expect(response).to have_http_status(:not_found)

    expect([preferences(user), preferences(other)]).to eq(before)
  end

  # Analytics scripts read document.location themselves, so Referrer-Policy
  # cannot keep the token out of a page_view: the pages must not load them.
  describe 'third-party analytics', :aggregate_failures do
    let(:analytics_hosts) { %w[googletagmanager plausible.io] }

    before { allow(Rails.env).to receive(:production?).and_return(true) }

    def unsubscribe_pages
      get unsubscribe_path(token: token, type: 'winback')
      show = response.body
      post unsubscribe_path(token: token, type: 'winback'), params: one_click
      created = response.body
      get unsubscribe_path(token: 'not-a-token')
      { show: show, create: created, invalid: response.body }
    end

    { 'Google Analytics' => { GA_MEASUREMENT_ID: 'G-TESTID', PLAUSIBLE_DOMAIN: nil },
      'Plausible' => { GA_MEASUREMENT_ID: nil, PLAUSIBLE_DOMAIN: 'spot2fish.test' } }.each do |name, ids|
      it "no unsubscribe page loads #{name}, while other home-layout pages still do" do
        allow(Rails.application.credentials).to receive_messages(ids)

        get root_path
        expect(analytics_hosts.any? { |host| response.body.include?(host) }).to be(true)

        unsubscribe_pages.each do |page, body|
          analytics_hosts.each { |host| expect(body).not_to include(host), "#{page} loads #{host}" }
          expect(body).not_to include('not-a-token') if page == :invalid
        end
      end
    end
  end

  describe 'request log' do
    let(:io) { StringIO.new }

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
      # The "Started GET ..." line comes from middleware built at boot; give the
      # stock middleware the replacement's message (as spec/requests/structured_log_spec.rb).
      allow_any_instance_of(Rails::Rack::Logger).to receive(:started_request_message) do |_logger, request|
        StructuredLog.started_entry(request)
      end
    end

    it 'request log line does not carry the token' do
      get unsubscribe_path(token: token, type: 'winback')
      post unsubscribe_path(token: token, type: 'winback'), params: one_click

      lines = io.string.lines.map { |line| JSON.parse(line) }.select { |entry| entry['event'] == 'request' }
      expect(lines.map { |line| [line['method'], line['path'], line['status']] })
        .to eq([['GET', '/unsubscribe', 200], ['POST', '/unsubscribe', 200]])
      expect(io.string).not_to include(token)
      expect(io.string).not_to include(user.email)
    end
  end

  describe 'Sentry', :sentry_capture, sentry_traces: 1.0 do
    let(:headers) { { 'HTTP_REFERER' => "https://www.example.com/unsubscribe?token=#{token}&type=winback" } }

    it 'Sentry error events and transactions from /unsubscribe do not carry the token' do
      get unsubscribe_path(token: token, type: 'winback'), headers: headers
      post unsubscribe_path(token: token, type: 'winback'), params: one_click, headers: headers
      allow(User).to receive(:find_by_token_for).and_raise(RuntimeError, 'token lookup failed')
      expect { get unsubscribe_path(token: token, type: 'winback'), headers: headers }
        .to raise_error(RuntimeError, 'token lookup failed')
      expect { post unsubscribe_path(token: token), params: one_click, headers: headers }
        .to raise_error(RuntimeError, 'token lookup failed')

      expect(sentry_error_events.size).to eq(2)
      expect(sentry_transactions.size).to eq(4)
      expect(sentry_transactions.map { |t| sent(t)['transaction'] })
        .to eq(%w[UnsubscribesController#show UnsubscribesController#create] * 2)
      sentry_events.each do |event|
        expect(sent(event).to_json).not_to include(token)
        expect(sent(event).to_json).not_to include(user.email)
      end
      expect(sent(sentry_error_events.first)['request']['url']).to eq('http://www.example.com/unsubscribe')
    end
  end
end
