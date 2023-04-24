# frozen_string_literal: true

require 'test_helper'

class SpotTest < ActiveSupport::TestCase
  setup do
    @spot = Spot.new
  end

  test 'presence of name' do
    @spot.valid?
    assert_includes(
      @spot.errors.details[:name],
      { error: :blank }
    )
  end
end
