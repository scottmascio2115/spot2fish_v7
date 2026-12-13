# frozen_string_literal: true

require 'rails_helper'

# QA (S2F-010): the signed token, not the session, decides whose email stops,
# and the page works for every kind of visitor that can open an email link.
RSpec.describe 'One-click unsubscribe (QA edge cases)', type: :request do
  let(:member) { create(:user, email_enrolled: true) }
  let(:token) { member.generate_token_for(:unsubscribe) }
  let(:one_click) { { 'List-Unsubscribe' => 'One-Click' } }

  it 'acts on the token owner, not on a different signed-in user' do
    visitor = create(:user, email_enrolled: true)
    sign_in visitor

    get unsubscribe_path(token: token, type: 'winback')
    expect(response).to have_http_status(:ok)
    post unsubscribe_path(token: token, type: 'winback'), params: one_click

    expect(response).to have_http_status(:ok)
    expect(member.reload.email_opt_outs).to eq(%w[winback])
    expect(visitor.reload.email_opt_outs).to eq([])
    expect(visitor.email_enrolled).to be(true)
  end

  it 'serves a signed-in member who has not agreed to the terms, without redirecting to the EULA' do
    member.update_column(:agreed_to_terms, false)
    sign_in member

    get unsubscribe_path(token: token)
    expect(response).to have_http_status(:ok)
    post unsubscribe_path(token: token), params: one_click

    expect(response).to have_http_status(:ok)
    expect(member.reload.email_enrolled).to be(false)
  end

  it 'renders the confirmation, result and invalid pages in the iOS app (:app variant)' do
    headers = { 'User-Agent' => 'Spot2fish iOS (Turbo Native)' }

    get unsubscribe_path(token: token, type: 'winback'), headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('reminders about your saved spots and catches')
    expect(response.parsed_body.css('form[method="post"] button.m3-btn--filled').size).to eq(1)

    post unsubscribe_path(token: token, type: 'winback'), params: one_click, headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("You're unsubscribed")

    get unsubscribe_path(token: 'nope'), headers: headers
    expect(response).to have_http_status(:not_found)
    expect(response.body).to include("This unsubscribe link isn't valid")
  end

  it 'lets a locked-out member unsubscribe' do
    member.update_columns(locked_at: Time.current, failed_attempts: 10)

    post unsubscribe_path(token: token, type: 'winback'), params: one_click

    expect(response).to have_http_status(:ok)
    expect(member.reload.email_opt_outs).to eq(%w[winback])
  end

  it 'rejects a token for a member who has since been deleted' do
    stale = token
    member.destroy!

    post unsubscribe_path(token: stale, type: 'winback'), params: one_click

    expect(response).to have_http_status(:not_found)
  end

  # Turbo Drive submits the page's form with this Accept header and refuses to
  # render a 200 HTML answer ("Form responses must redirect to another
  # location"): the member would stay on the confirmation page, never seeing
  # "You're unsubscribed". A Turbo submission gets a turbo-stream that swaps
  # the result into the page's #unsubscribe container.
  it 'the confirmation button shows the result in a browser running Turbo Drive' do
    get unsubscribe_path(token: token, type: 'winback')
    page = response.parsed_body
    form = page.at_css('#unsubscribe form[method="post"]')
    expect(form).to be_present
    expect(form['data-turbo']).not_to eq('false')

    post form['action'], headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' }

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('text/vnd.turbo-stream.html'),
                                   "Turbo got #{response.media_type}; it shows nothing"
    stream = Nokogiri::HTML5.fragment(response.body).at_css('turbo-stream[action="replace"][target="unsubscribe"]')
    expect(stream).to be_present
    expect(stream.at_css('template').inner_html).to include("You're unsubscribed",
                                                            'reminders about your saved spots and catches')
    expect(member.reload.email_opt_outs).to eq(%w[winback])
    expect(member.email_enrolled).to be(true)
  end

  it 'the confirmation button posts the type through, so it opts out of that type only' do
    get unsubscribe_path(token: token, type: 'winback')
    action = response.parsed_body.at_css('form[method="post"]')['action']

    post action

    expect(member.reload.email_opt_outs).to eq(%w[winback])
    expect(member.email_enrolled).to be(true)
  end
end
