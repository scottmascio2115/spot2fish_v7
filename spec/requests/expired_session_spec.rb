# frozen_string_literal: true

require 'rails_helper'

# A page left open after its session ended (cookie expired or cleared, signed
# out in another tab) still has its forms. Submitting one fails the CSRF check;
# that used to render Rails' static 422 "The change you wanted was rejected"
# page, a dead end with no way on. Now the visitor is sent to sign in, and the
# request still changes nothing.
#
# Forgery protection is off in the test environment, which is why no other spec
# met this: it is switched on here, as it is in production.
RSpec.describe 'Submitting a form after the session has ended', type: :request do
  around do |example|
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  let(:user) { create(:user) }
  let(:post_record) { create(:post) }

  before { sign_in user }

  def like_without_a_valid_token(headers = {})
    post likes_path(likeable_type: 'Post', likeable_id: post_record.id),
         params: { authenticity_token: 'from-a-session-that-is-gone' }, headers: headers
  end

  it 'sends a card form (Turbo Stream request) to sign in instead of the 422 page' do
    expect { like_without_a_valid_token('Accept' => 'text/vnd.turbo-stream.html, text/html') }
      .not_to change(Like, :count)

    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(new_user_session_path)
    expect(flash[:alert]).to eq('Your session expired. Please sign in again to continue.')
  end

  it 'does the same for a plain HTML form' do
    expect { post posts_path, params: { post: { body: 'never saved' }, authenticity_token: 'stale' } }
      .not_to change(Post, :count)

    expect(response).to redirect_to(new_user_session_path)
  end

  it 'answers a script request with 422 and no redirect' do
    expect { like_without_a_valid_token('Accept' => 'application/json') }.not_to change(Like, :count)

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to be_empty
  end

  it 'leaves a request with a valid token alone' do
    get feed_path
    token = response.body[/name="csrf-token" content="([^"]+)"/, 1]

    expect do
      post likes_path(likeable_type: 'Post', likeable_id: post_record.id),
           params: { authenticity_token: token }, headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }
    end.to change(Like, :count).by(1)
  end
end
