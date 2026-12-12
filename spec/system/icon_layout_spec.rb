# frozen_string_literal: true

require 'rails_helper'

# Icons are Material Symbols ligatures: a span whose text is the icon's name,
# drawn as a glyph once the icon font has loaded. Before that (slow network, or
# the font host not answering at all) the name must not take up room as text,
# or the page rearranges itself when the font arrives and a tap lands on the
# wrong row. The system-spec browser never reaches the font host
# (spec/support/capybara.rb), so these pages render exactly that state.
RSpec.describe 'Icon layout without the icon font', type: :system, js: true do
  let(:me) { create(:user) }

  def icon_boxes
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll('.material-symbols-outlined'))
        .filter((icon) => icon.getClientRects().length > 0)
        .map((icon) => ({ name: icon.textContent.trim(), width: icon.getBoundingClientRect().width,
                          height: icon.getBoundingClientRect().height,
                          size: parseFloat(getComputedStyle(icon).fontSize) }))
    JS
  end

  def expect_square_icons
    boxes = icon_boxes
    expect(boxes).not_to be_empty
    stretched = boxes.reject do |box|
      (box['width'] - box['size']).abs <= 0.5 && (box['height'] - box['size']).abs <= 0.5
    end
    expect(stretched).to be_empty
  end

  across_viewports do
    it 'keeps every icon one em square on the More menu and the feed' do
      sign_in_as(me)

      visit menu_path
      expect(page).to have_button('Sign Out')
      expect_square_icons

      visit feed_path
      expect(page).to have_css("[aria-label='Filter feed by type']")
      expect_square_icons
    end
  end
end
