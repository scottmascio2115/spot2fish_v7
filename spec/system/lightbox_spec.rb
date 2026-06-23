# frozen_string_literal: true

require 'rails_helper'

# Clicking a content photo opens it full-screen in a dialog, and it can be
# dismissed. Runs at both desktop and mobile viewports via `across_viewports`.
RSpec.describe 'Image lightbox', type: :system, js: true do
  across_viewports do
    let(:me)     { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com', display_name: 'Mike') }

    # A post (with a photo) by someone `me` follows, so it surfaces in the feed.
    let(:post_with_photo) do
      create(:post, user: angler, body: 'Caught a big one!').tap do |post|
        post.photo.attach(io: StringIO.new('img'), filename: 'catch.png', content_type: 'image/png')
      end
    end

    before do
      me.follow(angler)
      post_with_photo
      sign_in_as(me)
      visit feed_path
    end

    it 'opens the photo full-screen and closes again' do
      expect(page).to have_no_css('dialog.m3-lightbox')

      find('.m3-post-card__photo').click

      expect(page).to have_css('dialog.m3-lightbox img.m3-lightbox__img', visible: :visible)

      find('.m3-lightbox__close').click

      expect(page).to have_no_css('dialog.m3-lightbox')
    end
  end
end
