# frozen_string_literal: true

require 'rails_helper'

# The guards every controller inherits from ApplicationController, each proved
# from both sides: who is stopped, and who must not be.
RSpec.describe 'Application-wide guards', type: :request do
  let(:turbo_stream) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

  describe 'terms agreement (ensure_eula!)' do
    # Acceptance is validated on create, so withdraw it afterwards.
    let(:not_agreed) { create(:user).tap { |user| user.update_column(:agreed_to_terms, false) } }

    it 'signs out a member who has not agreed and sends them to the home page' do
      sign_in not_agreed

      get feed_path

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')
      get feed_path
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'sends the iOS app to the sign-in screen instead' do
      sign_in not_agreed

      get feed_path, headers: { 'User-Agent' => native_ua }

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'lets a member who agreed through' do
      sign_in create(:user)

      get feed_path

      expect(response).to have_http_status(:ok)
    end

    it 'leaves a signed-out visitor on a public page alone' do
      get ai_fishing_guide_path

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'blocks hide permalinks (hide_from_blocked!)' do
    let(:author) { create(:user) }
    let(:post_record) { create(:post, user: author, body: 'PERMALINK-BODY') }

    it 'answers a blocked angler like a missing record, in either direction' do
      [->(viewer) { author.block(viewer) }, ->(viewer) { viewer.block(author) }].each do |block|
        viewer = create(:user)
        block.call(viewer)
        sign_in viewer

        get post_path(post_record)

        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
      end
    end

    it 'shows the post to an angler with no block' do
      sign_in create(:user)

      get post_path(post_record)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('PERMALINK-BODY')
    end

    it 'keeps showing it to an admin on either side of a block (moderation)' do
      admin = create(:user, admin: true)
      author.block(admin)
      sign_in admin

      get post_path(post_record)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('PERMALINK-BODY')
    end
  end

  describe 'suspended posters (block_suspended_poster)' do
    let(:suspended) { create(:user) }
    let(:message) { 'Your account is under review while reported content is checked.' }

    before do
      3.times { create(:report, reportable: create(:post, user: suspended)) }
      sign_in suspended
    end

    it 'refuses a new post from a plain form, sends them back and says why' do
      expect { post posts_path, params: { post: { body: 'not while suspended' } } }.not_to change(Post, :count)

      expect(response).to redirect_to(feed_path)
      expect(flash[:alert]).to start_with(message)
    end

    it 'answers a Turbo Stream form with a flash on the page, shown once' do
      expect do
        post posts_path, params: { post: { body: 'not while suspended' } }, headers: turbo_stream
      end.not_to change(Post, :count)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('<turbo-stream action="prepend" target="flash">', 'under review while reported')

      get ai_fishing_guide_path
      expect(response.body).not_to include('under review while reported')
    end

    it 'does not stop a member in good standing' do
      sign_in create(:user)

      expect { post posts_path, params: { post: { body: 'tight lines' } } }.to change(Post, :count).by(1)
    end
  end

  describe 'actions every controller would inherit' do
    it 'leaves no sentry_test action on ApplicationController' do
      expect(ApplicationController.action_methods).not_to include('sentry_test')
      expect('Admin::SentryTestsController'.safe_constantize&.superclass).to eq(Admin::BaseController)
    end
  end
end
