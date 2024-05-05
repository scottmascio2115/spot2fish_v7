# frozen_string_literal: true

require 'test_helper'

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  include Warden::Test::Helpers

  # Screen
  # driven_by :selenium, screen_size: [1400, 1400]

  # NO Screen
  driven_by :selenium, using: :headless_chrome, screen_size: [1400, 1400]
end
