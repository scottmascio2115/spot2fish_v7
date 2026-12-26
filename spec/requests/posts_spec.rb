# frozen_string_literal: true

require 'rails_helper'
require 'webmock/rspec/matchers'

RSpec.describe 'Posts', type: :request do
  include WebMock::API
  include WebMock::Matchers

  let(:user) { create(:user) }

  describe 'POST /posts' do
    it 'requires authentication' do
      post posts_path, params: { post: { body: 'Hi' } }
      expect(response).to redirect_to(new_user_session_path)
    end

    context 'when signed in' do
      before { sign_in user }

      it 'creates a post for the current user' do
        expect do
          post posts_path, params: { post: { body: 'Tight lines!' } }
        end.to change(user.posts, :count).by(1)
        expect(response).to redirect_to(feed_path)
      end

      it 'rejects an empty post' do
        expect do
          post posts_path, params: { post: { body: '' } }
        end.not_to change(Post, :count)
      end

      it 'blocks a suspended user from posting' do
        3.times { create(:report, reportable: create(:post, user: user)) }

        expect do
          post posts_path, params: { post: { body: 'Sneaky post' } }
        end.not_to change(Post, :count)
        expect(response).to redirect_to(feed_path)
        follow_redirect!
        expect(response.body).to include('under review')
      end

      it 're-renders the composer inline (422) with the error when a turbo submit is empty' do
        post posts_path, params: { post: { body: '' } },
                         headers: { 'Accept' => 'text/vnd.turbo-stream.html' }
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(response.body).to include('post_composer')
        expect(response.body).to include('Post must have text, a photo, or a link')
      end

      it 'creates a link-only post and enqueues unfurling for a web link' do
        expect do
          post posts_path, params: { post: { link_url: 'https://example.com/article' } }
        end.to change(user.posts, :count).by(1)
        expect(UnfurlLinkJob).to have_been_enqueued.with(user.posts.last.id)
        expect(user.posts.last.link_provider).to eq('web')
      end

      # S2F-180: an IPv4-compatible IPv6 answer (::/96) wraps the cloud
      # metadata address; the post keeps its bare link card and nothing is fetched.
      it 'never fetches a pasted link whose host resolves to an IPv4-compatible IPv6 address' do
        WebMock.enable!
        WebMock.disable_net_connect!
        stub_request(:any, /.*/).to_return(status: 200, body: '<meta property="og:title" content="Metadata">')
        allow(Resolv).to receive(:getaddresses).with('compat.example.test').and_return(['::169.254.169.254'])

        perform_enqueued_jobs(only: UnfurlLinkJob) do
          post posts_path, params: { post: { link_url: 'https://compat.example.test/latest/meta-data/' } }
        end

        expect(response).to redirect_to(feed_path)
        saved = user.posts.last
        expect(saved).to have_attributes(link_url: 'https://compat.example.test/latest/meta-data/',
                                         link_provider: 'web', link_title: be_blank,
                                         link_description: be_blank, link_image_url: be_blank)
        expect(a_request(:any, /.*/)).not_to have_been_made
      ensure
        WebMock.allow_net_connect!
        WebMock.reset!
        WebMock.disable!
      end

      it 'does not enqueue unfurling for a video link' do
        post posts_path, params: { post: { link_url: 'https://youtu.be/dQw4w9WgXcQ' } }
        expect(UnfurlLinkJob).not_to have_been_enqueued
        expect(user.posts.last.link_provider).to eq('youtube')
      end

      it 'does not enqueue unfurling for a shared-catch link' do
        [create(:catch, :public), create(:catch, public: false)].each do |shared|
          url = catch_share_url(CatchShare.token_for(shared))
          post posts_path, params: { post: { link_url: url } }
          expect(user.posts.last).to have_attributes(link_url: url, link_provider: 'web')
        end
        expect(UnfurlLinkJob).not_to have_been_enqueued
      end

      it 'enqueues photo moderation when a post is created with a photo', :photo_moderation do
        post posts_path,
             params: { post: { body: 'My catch', photo: fixture_file_upload('sample.png', 'image/png') } }
        expect(ModeratePhotoJob).to have_been_enqueued.with('Post', user.posts.last.id, 'photo')
      end

      it 'does not enqueue photo moderation for a text-only post', :photo_moderation do
        post posts_path, params: { post: { body: 'No photo here' } }
        expect(ModeratePhotoJob).not_to have_been_enqueued
      end
    end
  end

  describe 'feed rendering of links' do
    before { sign_in user }

    it 'renders a youtube post as a privacy-friendly embed iframe' do
      create(:post, user: user, body: 'Watch this', link_url: 'https://youtu.be/dQw4w9WgXcQ')
      get feed_path
      expect(response.body).to include('youtube-nocookie.com/embed/dQw4w9WgXcQ')
      expect(response.body).to include('<iframe')
    end

    it "embeds a Vimeo link with Vimeo's tracking turned off" do
      vimeo_post = create(:post, user: user, body: 'Watch this', link_url: 'https://vimeo.com/123456789')
      get feed_path

      frames = response.parsed_body.css('.m3-post-card__embed iframe').pluck('src')
      expect(frames).to eq(['https://player.vimeo.com/video/123456789?dnt=1'])
      expect(vimeo_post.reload.link_url).to eq('https://vimeo.com/123456789')
    end

    it 'renders a blog post as a link card, not an iframe' do
      create(:post, user: user, body: 'Read this', link_url: 'https://example.com/post',
                    link_title: 'A Great Read')
      get feed_path
      expect(response.body).to include('m3-post-card__link-card')
      expect(response.body).to include('A Great Read')
    end

    it 'subscribes a not-yet-unfurled web link to its turbo stream for the async update' do
      post = create(:post, user: user, body: 'Read this', link_url: 'https://example.com/post')
      get feed_path
      expect(response.body).to include("id=\"#{ActionController::Base.helpers.dom_id(post, :link)}\"")
      expect(response.body).to include('turbo-cable-stream-source')
    end

    it 'does not subscribe once a web link has been unfurled' do
      create(:post, user: user, body: 'Read this', link_url: 'https://example.com/post',
                    link_title: 'A Great Read')
      get feed_path
      expect(response.body).not_to include('turbo-cable-stream-source')
    end
  end

  # S2F-167: such a post keeps no copy of the catch, so its card says nothing
  # about it and never waits for a preview.
  describe 'a shared-catch link' do
    let(:shared) do
      create(:catch, :public, user: create(:user, display_name: 'Dan Share'), fish: create(:fish, name: 'Walleye'))
    end
    let(:url) { catch_share_url(CatchShare.token_for(shared)) }
    let(:card) { response.parsed_body.at_css('.m3-post-card__link-card') }

    before do
      sign_in user
      create(:post, user: user, body: 'Look at this', link_url: url)
    end

    it 'shows a plain card for a shared-catch link' do
      # Off or on, the link's flag changes nothing here: the card is a guard.
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:catch_share_link, anything).and_return(false)
      get feed_path

      expect(card.name).to eq('a')
      expect(card['href']).to eq(url)
      expect(card['target']).to eq('_blank')
      expect(card['rel']).to eq('noopener noreferrer nofollow')
      expect(card.at_css('.m3-post-card__link-title').text).to eq('A catch shared on Spot2fish')
      expect(card.css('img, .m3-post-card__link-desc')).to be_empty
      expect(response.body).not_to include('Loading preview')
      expect(response.body).not_to include('Walleye')
      expect(response.body).not_to include('Dan Share')

      before = card.to_html
      shared.update!(public: false)
      get feed_path
      expect(response.parsed_body.at_css('.m3-post-card__link-card').to_html).to eq(before)
    end

    it "shows the same plain card for the address of the catch's photo, and never fetches it" do
      post posts_path, params: { post: { body: 'Just the photo', link_url: "#{url}/photo" } }
      expect(UnfurlLinkJob).not_to have_been_enqueued
      get post_path(user.posts.last)

      expect(card['href']).to eq("#{url}/photo")
      expect(card.at_css('.m3-post-card__link-title').text).to eq('A catch shared on Spot2fish')
      expect(response.body).not_to include('Loading preview')
      expect(response.body).not_to include('turbo-cable-stream-source')
    end

    it 'never prints preview text a post already holds' do
      user.posts.last.update!(link_title: '24 in walleye', link_description: 'Caught in Duluth',
                              link_image_url: 'https://example.com/fish.jpg')
      get feed_path

      expect(card.at_css('.m3-post-card__link-title').text).to eq('A catch shared on Spot2fish')
      expect(response.body).not_to include('24 in walleye')
      expect(response.body).not_to include('Caught in Duluth')
      expect(response.body).not_to include('fish.jpg')
    end

    it 'does not subscribe a shared-catch link to preview updates' do
      get feed_path

      expect(card).to be_present
      expect(response.body).not_to include('turbo-cable-stream-source')
    end
  end

  describe 'GET /posts/:id (visibility of reported posts)' do
    before { sign_in user }

    it 'shows a post that is not under review' do
      visible = create(:post, user: user, body: 'A clean post')
      get post_path(visible)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('A clean post')
    end

    it 'hides a reported post from other members behind a redirect' do
      reported = create(:post, body: 'Reported post')
      create(:report, reportable: reported)
      get post_path(reported)
      expect(response).to redirect_to(feed_path)
    end

    it 'still lets the author view their own reported post' do
      own = create(:post, user: user, body: 'My flagged post')
      create(:report, reportable: own)
      get post_path(own)
      expect(response).to have_http_status(:ok)
    end

    it 'lets an admin view a reported post for moderation' do
      sign_in create(:user, :admin)
      reported = create(:post, body: 'Reported post')
      create(:report, reportable: reported)
      get post_path(reported)
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'DELETE /posts/:id' do
    before { sign_in user }

    it 'deletes the owner own post' do
      own = create(:post, user: user)
      expect do
        delete post_path(own)
      end.to change(Post, :count).by(-1)
    end

    context "when the post is another angler's" do
      let!(:other) { create(:post) }

      it 'refuses in HTML: nothing is deleted and the answer does not say it was' do
        expect { delete post_path(other) }.not_to change(Post, :count)

        expect(response).to redirect_to(feed_path)
        expect(flash[:notice]).to be_nil
        expect(flash[:alert]).to eq('You can only delete your own posts.')
      end

      it 'refuses in Turbo Stream: 403, the card stays and the refusal is shown' do
        expect { delete post_path(other), as: :turbo_stream }.not_to change(Post, :count)

        expect(response).to have_http_status(:forbidden)
        expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
        expect(response.body).not_to include('action="remove"')
        expect(response.body).to include('target="flash"', 'You can only delete your own posts.')
      end
    end

    it 'answers the owner in Turbo Stream by removing the card' do
      own = create(:post, user: user)

      expect { delete post_path(own), as: :turbo_stream }.to change(Post, :count).by(-1)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('action="remove"', "post_#{own.id}")
    end
  end
end
