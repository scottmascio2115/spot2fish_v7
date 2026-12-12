# frozen_string_literal: true

require 'rails_helper'

# Every form the iOS app can submit, swept from the router so a new route is
# covered the day it is added. It exists to catch two failures:
#
# * The app's CSRF token is often stale. The shell loads its five tabs at once
#   whenever there is no session cookie (signed out, or any cold start: iOS
#   drops the session cookie when the app is killed). Each request starts a
#   session with its own token and only the last Set-Cookie survives. So for
#   every state-changing route, a native request carrying a token the session
#   never issued, from our own origin (WKWebView sends Origin on every POST,
#   PATCH, PUT and DELETE), must get past the CSRF check, signed in or out.
# * The protection must still be real: the same request from a browser is
#   refused. The test environment turns forgery protection off by default,
#   which is why the ordinary request specs never saw the bug; this sweep
#   turns it on and proves it bites.
#
# The check is the CSRF verdict itself (spec/support/csrf_probe.rb), not the
# response: most of these requests fail later for other reasons (made-up ids,
# missing params), and that is fine. Focused cases with real records:
# spec/requests/native_stale_csrf_spec.rb, native_account_recovery_spec.rb.
RSpec.describe 'iOS app forms and CSRF', :route_sweep, type: :request do
  sweep = CsrfProbe::Sweep

  around do |example|
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  let(:member) { create(:user) }
  let(:native) { { 'User-Agent' => sweep::NATIVE_UA, 'Origin' => sweep::ORIGIN } }
  let(:browser) { { 'Origin' => sweep::ORIGIN } }

  def send_with_stale_token(entry, headers)
    public_send(entry.verb.downcase, entry.path, params: { authenticity_token: 'token-from-a-lost-session' },
                                                 headers: headers)
  rescue StandardError
    nil # Failing after the CSRF check (made-up ids, missing params) is fine here.
  end

  # Signed out, then signed in: Devise's account forms only check CSRF signed
  # out, everything else only signed in. Returns every CSRF verdict reached.
  def verdicts_for(entry, headers)
    CsrfProbe.reset
    send_with_stale_token(entry, headers)
    sign_in member
    send_with_stale_token(entry, headers)
    CsrfProbe.verdicts.dup
  end

  it 'sweeps the forms the app is built around' do
    expect(sweep.entries.map(&:key))
      .to include('likes#create', 'spots#update', 'comments#create', 'catches#create', 'spots#quick',
                  'users/passwords#create', 'users/registrations#create', 'api/v1/device_tokens#create')
  end

  it 'leaves out only the state-changing routes listed as outside ApplicationController' do
    left_out = (sweep.state_changing_app_routes - sweep.entries).map(&:key).uniq

    expect(left_out).to match_array(sweep::OUTSIDE_APPLICATION_CONTROLLER.keys)
  end

  sweep.entries.each do |entry|
    it "accepts the app's stale token from our origin for #{entry.label}" do
      expect(verdicts_for(entry, native)).not_to include(false)
    end

    next if sweep::NO_CSRF_BY_DESIGN.key?(entry.key)

    it "still refuses a browser's stale token for #{entry.label}" do
      expect(verdicts_for(entry, browser)).to include(false)
    end
  end
end
