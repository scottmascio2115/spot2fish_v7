# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Blog', type: :system, js: true do
  across_viewports do
    let!(:published) do
      BlogPost.create!(title: 'Catching Redfish', content: 'How to catch reds at dawn.',
                       slug: 'catching-redfish', published_date: Date.yesterday)
    end
    let!(:unpublished) do
      BlogPost.create!(title: 'Future Secrets', content: 'Not yet.',
                       slug: 'future-secrets', published_date: Date.tomorrow)
    end

    it 'lists only published posts to a guest' do
      visit blog_posts_path

      expect(page).to have_content('Catching Redfish')
      expect(page).to have_no_content('Future Secrets')
    end

    it 'opens a post from the list' do
      visit blog_posts_path

      click_link 'Catching Redfish'

      expect(page).to have_current_path(blog_post_path(published))
      expect(page).to have_content('How to catch reds at dawn.')
    end
  end
end
