# frozen_string_literal: true

require 'rails_helper'

# UnsubscribesController (GET/POST /unsubscribe?token=&type=): the two actions
# with a valid and an invalid token, plus the edges the deeper specs in
# one_click_unsubscribe_spec.rb and one_click_unsubscribe_qa_spec.rb do not
# reach: malformed params, a mail scanner's prefetch, a signed-in owner and a
# member who changed their address.
RSpec.describe UnsubscribesController, type: :request do
  let(:member) { create(:user, email_enrolled: true) }
  let(:bystander) { create(:user, email_enrolled: true) }
  let(:token) { member.generate_token_for(:unsubscribe) }
  let(:one_click) { { 'List-Unsubscribe' => 'One-Click' } }

  def state(user)
    user.reload.slice(:email_enrolled, :email_opt_outs)
  end

  describe 'GET /unsubscribe' do
    it 'shows the confirmation to a signed-out visitor without the token owner being named' do
      get unsubscribe_path(token: token, type: 'winback')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('You will stop getting reminders about your saved spots and catches.')
      expect(response.body).not_to include(member.email)
      expect(response.headers['Referrer-Policy']).to eq('no-referrer')
    end

    it 'never writes, even when a mail scanner prefetches the link with the one-click body in the query' do
      before = [state(member), state(bystander)]

      get unsubscribe_path(token: token, type: 'winback', 'List-Unsubscribe' => 'One-Click')
      get unsubscribe_path(token: token, 'List-Unsubscribe' => 'One-Click')

      expect(response).to have_http_status(:ok)
      expect([state(member), state(bystander)]).to eq(before)
    end

    it 'answers an invalid token with the 404 page and the same no-referrer policy' do
      get unsubscribe_path(token: 'made-up', type: 'winback')

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("This unsubscribe link isn't valid")
      expect(response.body).not_to include('made-up')
      expect(response.headers['Referrer-Policy']).to eq('no-referrer')
    end
  end

  describe 'POST /unsubscribe' do
    it 'opts the token owner out of the named type and leaves everyone else alone' do
      bystander_before = state(bystander)

      post unsubscribe_path(token: token, type: 'winback'), params: one_click

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("You're unsubscribed",
                                       'You will no longer get reminders about your saved spots and catches.')
      expect(state(member)).to eq('email_enrolled' => true, 'email_opt_outs' => %w[winback])
      expect(state(bystander)).to eq(bystander_before)
      expect(member.reload.email_type_enabled?(:winback)).to be(false)
    end

    it 'works for the signed-in owner of the link too' do
      sign_in member

      post unsubscribe_path(token: token, type: 'winback')

      expect(response).to have_http_status(:ok)
      expect(member.reload.email_opt_outs).to eq(%w[winback])
    end

    it 'treats a type sent as an array as no known type: opts out of all email' do
      post "/unsubscribe?token=#{CGI.escape(token)}&type[]=winback", params: one_click

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('You will no longer get all Spot2Fish emails.')
      expect(state(member)).to eq('email_enrolled' => false, 'email_opt_outs' => [])
    end

    it 'still answers a member who already opted out of everything' do
      member.update_column(:email_enrolled, false)

      post unsubscribe_path(token: token, type: 'winback'), params: one_click

      expect(response).to have_http_status(:ok)
      expect(state(member)).to eq('email_enrolled' => false, 'email_opt_outs' => %w[winback])
    end

    it 'keeps an old link working after the member changes their email address' do
      member.update_column(:email, 'new-address@example.com')

      post unsubscribe_path(token: token, type: 'winback'), params: one_click

      expect(response).to have_http_status(:ok)
      expect(member.reload.email_opt_outs).to eq(%w[winback])
    end

    it 'rejects a malformed or foreign token with a 404 and changes nobody' do
      before = [state(member), state(bystander)]

      post "/unsubscribe?token[k]=#{CGI.escape(token)}&type=winback", params: one_click
      expect(response).to have_http_status(:not_found)

      post unsubscribe_path(token: bystander.signed_id(purpose: :unsubscribe), type: 'winback'), params: one_click
      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("This unsubscribe link isn't valid")

      expect([state(member), state(bystander)]).to eq(before)
    end
  end
end
