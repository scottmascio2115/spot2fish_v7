# frozen_string_literal: true

require 'rails_helper'

# The home feed loads more items automatically as you scroll, rather than via a
# pager. Runs at both desktop and mobile viewports via `across_viewports`.
RSpec.describe 'Infinite scroll feed', type: :system, js: true do
  across_viewports do
    let(:me)     { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com', display_name: 'Mike') }

    before do
      me.follow(angler)
      # Two pages' worth (20 per page) so a second page exists to pull in.
      Array.new(25) { |i| create(:post, user: angler, body: format('SCROLLPOST-%02d', i)) }
      sign_in_as(me)
    end

    it 'pulls in the next page when the sentinel scrolls into view' do
      visit feed_path
      expect(page).to have_css('#feed_items .m3-post-card', count: 20)

      # Scroll to the bottom so the sentinel enters the viewport and auto-loads.
      page.execute_script('window.scrollTo(0, document.body.scrollHeight)')

      expect(page).to have_css('#feed_items .m3-post-card', count: 25)
    end
  end
end
