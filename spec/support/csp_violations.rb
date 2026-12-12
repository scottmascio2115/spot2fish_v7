# frozen_string_literal: true

# Every JS system example doubles as a Content Security Policy check: the
# policy is enforced, Chrome writes each thing it blocked to the console, and
# an example that leaves such a message behind fails. A new inline script,
# third-party host or embed that the policy does not allow is caught here
# rather than by a visitor.
module CspViolations
  MARKER = 'Content Security Policy'

  def self.in(driver)
    return [] unless driver.respond_to?(:browser) && driver.browser.respond_to?(:logs)

    driver.browser.logs.get(:browser).map(&:message).grep(/#{MARKER}/o)
  end
end

RSpec.configure do |config|
  config.after(:each, :js, type: :system) do |example|
    next if example.exception

    violations = CspViolations.in(page.driver)
    expect(violations).to be_empty, "the browser blocked content under the policy:\n#{violations.join("\n")}"
  end
end
