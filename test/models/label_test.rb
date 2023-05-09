# frozen_string_literal: true

require 'test_helper'

class LabeelTest < ActiveSupport::TestCase
  setup do
    @label = Label.new
  end

  test 'presence of name' do
    @label.valid?
    assert_includes(
      @label.errors.details[:name],
      { error: :blank }
    )
  end
end
