# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Moderation', type: :system, js: true do
  include ActionView::RecordIdentifier

  across_viewports do
    let(:me)     { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com') }

    describe 'reporting a post' do
      before { sign_in_as(me) }

      it 'hides the post from the feed once reported' do
        me.follow(angler)
        post = create(:post, user: angler, body: 'Questionable catch claim')

        visit feed_path
        expect(page).to have_content('Questionable catch claim')

        within "##{dom_id(post)}" do
          find('summary', text: 'Report').click
          select 'Spam', from: dom_id(post, :report_reason)
          click_button 'Submit report'
        end

        expect(page).to have_content('reported and hidden')
        expect(page).to have_no_content('Questionable catch claim')

        visit feed_path
        expect(page).to have_no_content('Questionable catch claim')
      end

      it 'hides a comment from the feed once reported' do
        post = create(:post, user: me)
        comment = create(:comment, commentable: post, user: angler, body: 'Buy followers cheap!!')

        visit feed_path
        expect(page).to have_content('Buy followers cheap!!')

        within "##{dom_id(comment)}" do
          find('summary', text: 'Report').click
          select 'Spam', from: dom_id(comment, :report_reason)
          click_button 'Submit report'
        end

        expect(page).to have_content('reported and hidden')
        expect(page).to have_no_content('Buy followers cheap!!')

        visit feed_path
        expect(page).to have_no_content('Buy followers cheap!!')
        expect(page).to have_content('0 comments')
      end

      it 'hides a spot from the feed once reported' do
        me.follow(angler)
        spot = create(:spot, :public, users: [angler], name: 'Sketchy Honey Hole')

        visit feed_path
        expect(page).to have_content('Sketchy Honey Hole')

        within "##{dom_id(spot)}" do
          find('summary', text: 'Report').click
          select 'Spam', from: dom_id(spot, :report_reason)
          click_button 'Submit report'
        end

        expect(page).to have_content('reported and hidden')
        expect(page).to have_no_content('Sketchy Honey Hole')
      end
    end

    describe 'an admin reviewing the queue' do
      let(:admin) { create(:user, :admin, email: 'admin@example.com') }

      before { sign_in_as(admin) }

      it 'restores content when allowed' do
        post = create(:post, user: angler, body: 'Borderline post')
        create(:report, reportable: post, user: me)

        visit admin_reports_path
        expect(page).to have_content('Borderline post')

        click_button 'Allow'

        expect(page).to have_content('approved and restored')
        expect(post.reload).not_to be_under_review
      end

      it 'deletes content when removed' do
        post = create(:post, user: angler, body: 'Spammy post')
        create(:report, reportable: post, user: me)

        visit admin_reports_path
        accept_confirm { click_button 'Delete' }

        expect(page).to have_content('Content deleted')
        expect(Post.exists?(post.id)).to be(false)
      end
    end

    describe 'a suspended angler' do
      before do
        3.times { create(:report, reportable: create(:post, user: me)) }
        sign_in_as(me)
      end

      it 'sees a review banner instead of the composer' do
        visit feed_path
        expect(page).to have_content('Your account is under review')
        expect(page).to have_no_css('#post_composer')
      end

      it 'cannot see the New Spot button on the spots page' do
        visit spots_path
        expect(page).to have_no_link('New Spot')
      end
    end
  end
end
