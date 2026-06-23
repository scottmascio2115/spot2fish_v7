# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Comments', type: :system, js: true do
  across_viewports do
    let(:me) { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com') }

    before { sign_in_as(me) }

    def comment_field(post)
      "comment_body_post_#{post.id}"
    end

    it 'posts a comment that appears under the post and persists on reload' do
      post = create(:post, user: me, body: 'Nice snook today')
      visit feed_path

      within "#post_#{post.id}" do
        expect(page).to have_content('0 comments')
        fill_in_md comment_field(post), with: 'What bait did you use?'
        click_md_button 'Comment'
        expect(page).to have_content('What bait did you use?')
        expect(page).to have_content('1 comment')
        expect(page).to have_no_content('0 comments')
      end
      expect(post.comments.reload.last.body).to eq('What bait did you use?')

      visit feed_path
      expect(page).to have_content('What bait did you use?')
    end

    it 'toggles a like on a comment, updating the count' do
      post = create(:post, user: me)
      comment = create(:comment, commentable: post, user: angler, body: 'Tight lines!')
      visit feed_path

      within "#like_comment_#{comment.id}" do
        expect(page).to have_content('0')
        find('button').click
      end
      within("#like_comment_#{comment.id}") { expect(page).to have_content('1') }
      expect(comment.likes.reload.count).to eq(1)

      within("#like_comment_#{comment.id}") { find('button').click }
      within("#like_comment_#{comment.id}") { expect(page).to have_content('0') }
      expect(comment.likes.reload.count).to eq(0)
    end

    it 'shows two comments and reveals the rest via load more' do
      post = create(:post, user: me)
      create(:comment, commentable: post, body: 'First comment')
      create(:comment, commentable: post, body: 'Second comment')
      create(:comment, commentable: post, body: 'Third comment')
      visit feed_path

      within "#post_#{post.id}" do
        expect(page).to have_content('3 comments')
        expect(page).to have_link('Load more comments')

        click_on 'Load more comments'
        expect(page).to have_content('First comment')
        expect(page).to have_content('Second comment')
        expect(page).to have_content('Third comment')
      end
    end

    it 'orders comments by like count, most liked first, after reload' do
      post = create(:post, user: me)
      create(:comment, commentable: post, body: 'Quiet comment')
      popular = create(:comment, commentable: post, body: 'Popular comment')
      create(:like, likeable: popular, user: angler)
      visit feed_path

      within "#post_#{post.id} ##{ActionView::RecordIdentifier.dom_id(post, :comments_list)}" do
        ordered = page.all('.m3-comment__body').map(&:text)
        expect(ordered.index('Popular comment')).to be < ordered.index('Quiet comment')
      end
    end

    it 'lets the comment author delete their own comment' do
      post = create(:post, user: angler)
      me.follow(angler)
      comment = create(:comment, commentable: post, user: me, body: 'My own comment')
      visit feed_path

      within "##{ActionView::RecordIdentifier.dom_id(comment)}" do
        accept_confirm { find("button[aria-label='Delete comment']").click }
      end
      expect(page).to have_no_content('My own comment')
      expect(Comment.exists?(comment.id)).to be(false)
    end

    it 'lets the post owner moderate a comment left by someone else' do
      post = create(:post, user: me)
      comment = create(:comment, commentable: post, user: angler, body: 'Someone elses comment')
      visit feed_path

      expect(page).to have_content('1 comment')
      within "##{ActionView::RecordIdentifier.dom_id(comment)}" do
        accept_confirm { find("button[aria-label='Delete comment']").click }
      end
      expect(page).to have_no_content('Someone elses comment')
      expect(page).to have_content('0 comments')
      expect(Comment.exists?(comment.id)).to be(false)
    end
  end
end
