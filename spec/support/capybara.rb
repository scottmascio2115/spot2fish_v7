# frozen_string_literal: true

require 'capybara/rspec'
require 'selenium-webdriver'
require 'capybara/selenium/driver'
require_relative 'browser_startup'

# Headless Chrome for `js: true` system specs. Relies on Selenium Manager
# (bundled with selenium-webdriver 4.11+) to resolve the chromedriver binary,
# so we deliberately do NOT require 'webdrivers' here.
Capybara.register_driver :selenium_chrome_headless do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument('--headless=new')
  options.add_argument('--disable-gpu')
  options.add_argument('--no-sandbox')
  options.add_argument('--disable-dev-shm-usage')
  options.add_argument('--window-size=1400,1400')
  # The browser talks to the app under test and to nothing else. Every page
  # links fonts from a third-party host (and some load map tiles and video
  # embeds); a slow or late answer from one of them moved the layout under a
  # click or held a page's load, on some runs and not others. No spec asserts
  # on any of it, so every other host fails to resolve, at once.
  options.add_argument('--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost')

  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options,
                                      http_client: BrowserStartup::HttpClient.new)
end

Capybara.javascript_driver = :selenium_chrome_headless

# Chrome 158+ rejects the wildcard origin that Capybara 3.40 (latest) passes to
# `Storage.clearDataForOrigin` when it resets the session between examples
# ("invalid argument: * is not a valid URL"), which errors every JS system spec.
# Clear cookies browser-wide and storage for the app server's origin instead.
# Remove once Capybara ships a fix.
module ChromeWildcardStorageClearFix
  def execute_cdp(cmd, params = {})
    return super unless cmd == 'Storage.clearDataForOrigin' && params[:origin] == '*'

    super('Network.clearBrowserCookies')
    origin = Capybara.current_session.server&.base_url
    super(cmd, params.merge(origin: origin)) if origin
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeWildcardStorageClearFix)

# CI runners are slower and headless Chrome cold-starts add latency, so JS specs
# (form submit -> Devise redirect -> feed render) can exceed the local 5s budget.
# Give CI more headroom to avoid flaky timeouts without slowing local runs.
Capybara.default_max_wait_time = ENV['CI'].present? ? 15 : 5
Capybara.disable_animation = true
Capybara.server = :puma, { Silent: true }

RSpec.configure do |config|
  # Plain system specs run without JS (rack_test); tag a spec `js: true` to get
  # a real browser. Most of this app's forms are @material/web custom elements
  # that only work under a JS driver, so form-driven specs must use `js: true`.
  config.before(:each, type: :system) do
    driven_by :rack_test
  end

  config.before(:each, type: :system, js: true) do
    driven_by :selenium_chrome_headless
    # Start (or confirm) the browser here, with a short timeout and a bounded
    # retry, so a browser that comes up stuck costs about a minute instead of failing
    # the first examples. See spec/support/browser_startup.rb.
    begin
      BrowserStartup.ensure_ready(page.driver, window_size: VIEWPORT_SIZES.fetch(:desktop))
    rescue BrowserStartup::Failed
      # Fail this example now: under the JS driver the failure screenshot would
      # start yet another browser and wait minutes on it.
      driven_by :rack_test
      raise
    end
    ViewportSizer.resize(page.driver, :desktop) unless RSpec.current_example.metadata[:viewport]
  end
end
