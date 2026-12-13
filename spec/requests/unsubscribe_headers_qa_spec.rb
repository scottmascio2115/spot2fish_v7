# frozen_string_literal: true

require 'rails_helper'

# QA (S2F-014): the List-Unsubscribe header a real member email carries works as
# a one-click opt-out (RFC 8058: a signed-out POST to exactly that URL), and the
# signed link keeps the scheme and port of mailer_site_url.
RSpec.describe 'Unsubscribe links in member emails (QA)', type: :request do
  def header_url(mail) = mail['List-Unsubscribe'].value.delete_prefix('<').delete_suffix('>')

  it 'POSTing the List-Unsubscribe URL of a first-follower email unsubscribes the recipient only' do
    follow = create(:follow, followed: create(:user, email_enrolled: true),
                             follower: create(:user, email_enrolled: true))
    url = URI.parse(header_url(EngagementMailer.first_follower(follow.id)))

    post "#{url.path}?#{url.query}", params: { 'List-Unsubscribe' => 'One-Click' }

    expect(response).to have_http_status(:ok)
    expect(follow.followed.reload.email_enrolled).to be(false)
    expect(follow.follower.reload.email_enrolled).to be(true)
  end

  it 'keeps a non-default scheme and port from mailer_site_url in the link and header' do
    allow(Rails.configuration.x).to receive(:mailer_site_url).and_return('http://localhost:3024')
    member = create(:user)

    mail = WelcomeEmailer.send_welcome_email(member.id)
    link = Nokogiri::HTML(mail.body.decoded).css('a').find { |a| a.text.strip == 'Unsubscribe' }['href']

    expect(link).to start_with('http://localhost:3024/unsubscribe?token=')
    expect(header_url(mail)).to eq(link)
  end
end
