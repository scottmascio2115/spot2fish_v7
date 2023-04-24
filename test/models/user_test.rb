# frozen_string_literal: true

require 'test_helper'

class UserTest < ActiveSupport::TestCase
  test 'name' do
    assert_equal 'Fisherman', users(:fisherman).name
  end
end
