# frozen_string_literal: true

require 'test_helper'

class SpotsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'should redirect without unauthenticated user' do
    get spots_url
    assert_redirected_to '/users/sign_in'
  end

  test 'as an authenticated user - should get index ' do
    sign_in users(:fisherman)

    get spots_url
    assert_response :success
  end

  test 'as an authenticated user - should get show' do
    sign_in users(:fisherman)

    get spot_url(spots(:first))
    assert_response :success
  end

  test 'as an authenticated user - should patch update' do
    sign_in users(:fisherman)

    spot = spots(:first)

    patch spot_url(spot), params: { spot: { name: 'updated' } }
    assert_redirected_to spots_path
    assert_equal 'updated', spot.reload.name
  end

  test 'format turbo stream - as an authenticated user - should patch update' do
    sign_in users(:fisherman)

    spot = spots(:first)

    patch spot_url(spot), params: { spot: { name: 'updated' } }, as: :turbo_stream
    assert_response :success
    assert_equal 'updated', spot.reload.name
  end
end
