# frozen_string_literal: true

require 'rails_helper'

# S2F-211. A block hides each side's comments from the other, whichever of the
# two made it: on a feed card's top comments (CommentPreload), in the paged
# comments list (CommentsController#index) and in a single page's thread
# (comments/_section). And a trophy whose public spot has a pending report
# shows the redacted spot placeholder, as a private spot does.
#
# Each surface renders two cards or two threads, so a per-card query added by
# either rule makes prosopite raise here (criterion 5).
RSpec.describe 'Blocks hide comments both ways; trophies hide a spot under review', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  around { |example| travel_to(Time.zone.local(2026, 6, 15, 12)) { example.run } }

  describe 'comments across a block' do
    let(:viewer)    { create(:user) }
    let(:author)    { create(:user) }
    let(:other)     { create(:user) }
    let(:bystander) { create(:user) }
    let!(:posts)    { create_list(:post, 2, user: author) }

    before do
      viewer.follow(author)
      posts.each do |post|
        create(:comment, commentable: post, user: other, body: 'OTHER-SIDE-COMMENT')
        create(:comment, commentable: post, user: bystander, body: 'BYSTANDER-COMMENT')
      end
      sign_in viewer
    end

    shared_examples 'comments hidden across the block' do
      it 'hides the other side from the feed cards top comments' do
        get feed_path(type: 'posts')

        expect(response).to have_http_status(:ok)
        expect(response.body.scan('BYSTANDER-COMMENT').size).to eq(2)
        expect(response.body).not_to include('OTHER-SIDE-COMMENT')
      end

      it 'hides the other side from the paged comments list' do
        get post_comments_path(posts.first, page: 1), headers: { 'Accept' => 'text/vnd.turbo-stream.html' }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('BYSTANDER-COMMENT')
        expect(response.body).not_to include('OTHER-SIDE-COMMENT')
      end

      it "hides the other side from a post page's thread" do
        get post_path(posts.first)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('BYSTANDER-COMMENT')
        expect(response.body).not_to include('OTHER-SIDE-COMMENT')
      end
    end

    context 'when the commenter has blocked the viewer' do
      before { other.block(viewer) }

      it_behaves_like 'comments hidden across the block'
    end

    context 'when the viewer has blocked the commenter' do
      before { viewer.block(other) }

      it_behaves_like 'comments hidden across the block'
    end

    it 'shows every comment when there is no block' do
      get feed_path(type: 'posts')

      expect(response.body.scan('OTHER-SIDE-COMMENT').size).to eq(2)
      expect(response.body.scan('BYSTANDER-COMMENT').size).to eq(2)
    end
  end

  describe 'trophy cards on a public spot under review' do
    let(:viewer) { create(:user) }
    let(:angler) { create(:user) }
    let!(:spots) do
      [create(:spot, :public, users: [angler], name: 'Reportedcove', city: 'Duluth', state: 'MN'),
       create(:spot, :public, users: [angler], name: 'Reportedbend', city: 'Ely', state: 'MN')]
    end

    before do
      viewer.follow(angler)
      # Each catch is a new species, so it wins both of that species' trophies.
      spots.each { |spot| create(:catch, :public, :with_photo, user: angler, spot: spot, fish: create(:fish)) }
      sign_in viewer
    end

    def expect_redacted(body)
      expect(body).to include('m3-trophy-card')
      expect(body).not_to include('Reportedcove', 'Reportedbend', 'Duluth', 'Ely, Minnesota')
      expect(body).to include('Private spot')
    end

    context 'when both spots have a pending report' do
      before { spots.each { |spot| create(:report, reportable: spot) } }

      it 'redacts the spot on the trophy case' do
        get trophies_path

        expect(response).to have_http_status(:ok)
        expect_redacted(response.body)
      end

      it 'redacts the spot on a trophy page' do
        get trophy_path(Trophy.first)

        expect(response).to have_http_status(:ok)
        expect_redacted(response.body)
      end

      it "redacts the spot on the feed's Catches tab" do
        get feed_path(type: 'catches')

        expect(response).to have_http_status(:ok)
        expect_redacted(response.body)
      end

      it "redacts the spot on the angler's profile" do
        get profile_path(angler)

        expect(response).to have_http_status(:ok)
        expect_redacted(response.body)
      end
    end

    it 'names the spot again once the reports are dismissed' do
      spots.each { |spot| create(:report, reportable: spot, status: :dismissed) }

      get trophies_path

      expect(response.body).to include('Reportedcove', 'Duluth, Minnesota', 'Reportedbend')
      expect(response.body).not_to include('Private spot')
    end
  end
end
