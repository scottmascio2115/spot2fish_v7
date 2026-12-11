# frozen_string_literal: true

require 'rails_helper'

# Turbo submits every form with "Accept: text/vnd.turbo-stream.html, text/html"
# and keeps that header when it follows the redirect. The feed, Discover and
# the Anglers directory also have an infinite-scroll `index.turbo_stream.erb`,
# so a form that redirected to one of them used to be answered with the
# "append the next page" stream: the screen did not change. The visible case
# was the password reset: the new password was saved and the angler signed in,
# but the "Change your password" form stayed on screen.
RSpec.describe 'Following a Turbo form redirect to a paged index', type: :request do
  let(:turbo_form_accept) { 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' }
  let(:user) { create(:user) }

  describe 'completing a password reset' do
    it 'lands on the feed page itself, not on a stream of feed items' do
      token = user.send_reset_password_instructions

      reset = { reset_password_token: token, password: 'a-new-password', password_confirmation: 'a-new-password' }
      put user_password_path, params: { user: reset }, headers: { 'Accept' => turbo_form_accept }
      expect(response).to redirect_to(feed_path)

      get response.location, headers: { 'Accept' => turbo_form_accept }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/html')
      expect(response.body).to include('Filter feed by type')
    end
  end

  describe 'the paged indexes' do
    before { sign_in user }

    paged = { 'feed' => :feed_path, 'Discover' => :discover_path, 'the Anglers directory' => :profiles_path }
    paged.each do |name, helper|
      it "answers a first-page stream-accepting request for #{name} with the page" do
        get public_send(helper), headers: { 'Accept' => turbo_form_accept }

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('text/html')
      end

      it "still answers the infinite-scroll request for #{name} with a stream" do
        get public_send(helper, page: 2), headers: { 'Accept' => 'text/vnd.turbo-stream.html' }

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      end
    end
  end
end
