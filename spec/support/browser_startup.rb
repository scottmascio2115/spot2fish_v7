# frozen_string_literal: true

require 'net/protocol'
require 'capybara/selenium/driver'
require 'capybara/selenium/patches/persistent_client'

# Starts the headless browser once, up front, with a short timeout and a
# bounded retry, instead of letting the first system example start it lazily.
#
# Why: on a CI runner a fresh Chrome occasionally comes up unresponsive. The
# first WebDriver commands then sit in Selenium's default 120s read timeout,
# one after another (before hook, teardown, after hook), so the first
# examples fail with Net::ReadTimeout and the job runs ten minutes long, while
# every later example passes. Starting the browser here under a 30s
# timeout and replacing it when it does not answer turns that into a delay of
# about a minute with no failed example.
#
# This retries browser startup only. Examples are never retried: once the
# browser has answered, every command runs under Selenium's normal timeout and
# a failure is a failure.
module BrowserStartup
  ATTEMPTS = 3
  # A healthy start takes a few seconds, even on a cold runner.
  STARTUP_READ_TIMEOUT = 30
  # A browser that did not answer startup will not answer "quit" either.
  DISCARD_READ_TIMEOUT = 5

  STARTUP_ERRORS = [
    Net::ReadTimeout, Net::OpenTimeout, EOFError,
    Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EPIPE,
    Selenium::WebDriver::Error::WebDriverError
  ].freeze

  class Failed < StandardError; end

  # Capybara's keep-alive client, plus a read timeout that can be changed on a
  # connection that is already open (stock Selenium only applies it when the
  # connection is created).
  class HttpClient < Capybara::Selenium::PersistentClient
    def read_timeout=(seconds)
      super
      @http.read_timeout = seconds if @http
    end
  end

  class << self
    # Called from the `js: true` before hook. Does nothing once `driver` has a
    # browser that answered.
    def ensure_ready(driver, window_size:)
      return if ready.include?(driver)
      raise Failed, failures[driver] if failures.key?(driver)

      start_with_retry(driver, window_size)
      ready << driver
    end

    private

    def ready
      @ready ||= Set.new.compare_by_identity
    end

    def failures
      @failures ||= {}.compare_by_identity
    end

    def start_with_retry(driver, window_size)
      attempt = 1
      begin
        start(driver, window_size)
      rescue *STARTUP_ERRORS => e
        discard(driver)
        give_up(driver, e) if attempt >= ATTEMPTS

        report_retry(attempt, e)
        attempt += 1
        # retry-ok: this starts the browser process again, before any example
        # has used it; no example is ever retried. The cause (a hosted runner's
        # Chrome coming up unresponsive) is outside the repository, and every
        # retry is reported by report_retry below.
        retry
      end
    end

    # A retried startup leaves the run green, so say so where a reader looks:
    # the log, a warning annotation on the run, and the job summary.
    def report_retry(attempt, error)
      message = "[browser startup] attempt #{attempt} of #{ATTEMPTS} failed (#{summary(error)}); starting a new browser"
      warn message
      return unless ENV['GITHUB_ACTIONS']

      puts "::warning title=Browser startup was retried::#{message}"
      path = ENV.fetch('GITHUB_STEP_SUMMARY', nil)
      return if path.nil? || path.empty?

      File.write(path, "### Browser startup was retried\n\n- #{message}\n\nNo example was retried " \
                       "(docs/test_reliability.md).\n\n", mode: 'a')
    end

    def start(driver, window_size)
      client = driver.options[:http_client]
      normal_read_timeout = client.read_timeout
      client.read_timeout = STARTUP_READ_TIMEOUT

      browser = driver.browser # launches chromedriver and Chrome, opens the session
      # A stuck browser showed up in CI as the first window command never
      # returning, so prove the window and the page both answer before any
      # example depends on them.
      browser.manage.window.resize_to(*window_size)
      browser.execute_script('return document.readyState')

      client.read_timeout = normal_read_timeout
    end

    # Quits what can be quit (Selenium stops chromedriver even when the session
    # no longer answers) and gives the driver a new HTTP client, because the old
    # one keeps a connection to the chromedriver that was just stopped.
    def discard(driver)
      driver.options[:http_client].read_timeout = DISCARD_READ_TIMEOUT
      driver.quit
    rescue StandardError
      nil
    ensure
      driver.options[:http_client] = HttpClient.new
    end

    # Remembers the failure so the remaining examples fail at once instead of
    # each spending minutes on a browser that will not start.
    def give_up(driver, error)
      failures[driver] = "headless browser did not start in #{ATTEMPTS} attempts (last error: #{summary(error)})"
      raise Failed, failures[driver]
    end

    def summary(error)
      "#{error.class}: #{error.message.to_s.lines.first.to_s.strip}"
    end
  end
end
