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

# Selenium reuses one browser window for the whole run, so the window keeps the
# size the previous example left it at. Every JS example therefore asks for its
# viewport before it starts (desktop unless it is inside `across_viewports`),
# and this only talks to the browser when the size actually has to change: a
# real resize costs a few hundred milliseconds, and examples of one viewport
# run back to back.
module ViewportSizer
  class << self
    def resize(driver, viewport)
      browser = driver.browser
      return if @browser.equal?(browser) && @viewport == viewport

      browser.manage.window.resize_to(*VIEWPORT_SIZES.fetch(viewport))
      @browser = browser
      @viewport = viewport
    end
  end
end

module ViewportMacros
  def across_viewports(&block)
    VIEWPORT_SIZES.each_key do |viewport|
      context "[#{viewport}]", viewport: viewport do
        before { ViewportSizer.resize(page.driver, viewport) }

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
end
