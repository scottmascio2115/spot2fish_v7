# frozen_string_literal: true

# Runs a system spec's examples at both a desktop and a mobile viewport so the
# web and mobile experiences are exercised end-to-end from the same examples.
#
#   RSpec.describe 'Feed', type: :system, js: true do
#     across_viewports do
#       it '...' { ... }   # runs once on desktop, once on mobile
#     end
#   end
#
# The resize runs in a group-level `before` (which executes after Capybara's
# `driven_by` suite hook), so the Selenium window is already active.
VIEWPORT_SIZES = {
  desktop: [1400, 1400],
  mobile: [390, 844] # iPhone 12/13/14-ish portrait
}.freeze

module ViewportMacros
  def across_viewports(&block)
    VIEWPORT_SIZES.each do |viewport, (width, height)|
      context "[#{viewport}]", viewport: viewport do
        before { page.driver.browser.manage.window.resize_to(width, height) }
        class_exec(&block)
      end
    end
  end
end

# Available inside examples so the rare viewport-divergent assertion (e.g. the
# nav collapses the account name behind the drawer on phones) can branch.
module ViewportHelpers
  def viewport
    RSpec.current_example.metadata[:viewport]
  end

  def mobile?
    viewport == :mobile
  end
end

RSpec.configure do |config|
  config.extend ViewportMacros, type: :system
  config.include ViewportHelpers, type: :system

  # Selenium reuses one browser window for the whole run, so a mobile example
  # would leak its narrow size into the next spec. Reset to desktop after each
  # JS example; across_viewports' own before hook re-applies mobile where needed.
  config.after(:each, type: :system, js: true) do
    width, height = VIEWPORT_SIZES[:desktop]
    page.driver.browser.manage.window.resize_to(width, height)
  end
end
