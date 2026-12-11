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

  test 'as an authenticated user - should patch update as turbo frame' do
    sign_in users(:fisherman)

    spot = spots(:first)

    patch spot_url(spot), params: { spot: { name: 'updated' } }
    assert_redirected_to spots_path
    assert_equal 'updated', spot.reload.name
  end

  # rubocop:disable Layout/LineLength
  # test 'as an authenticated user - should create as turbo' do
  #   sign_in users(:fisherman)
  #
  #   assert_difference('Spot.count') do
  #     post spots_url(format: :turbo_stream),
  #          params: { spot: { name: 'Some name' } }
  #   end
  #
  #   element = "<turbo-stream action=\"prepend\" target=\"spots\"><template><turbo-frame id=\"spot_908005740\">\n  <div class=\"card mb-2 mt-3\">\n    <div class=\"card-header\">\n      Spot\n    </div>\n    <div class=\"card-body\">\n      <h5 class=\"card-title\"><a data-turbo-frame=\"_top\" href=\"/spots/908005740\">Some name</a></h5>\n      <p class=\"card-text\">Some example fishing spot info</p>\n      <a class=\"btn btn-outline-dark\" href=\"/spots/908005740/edit\">Edit</a>\n      <a class=\"btn btn-light\" data-turbo-method=\"delete\" rel=\"nofollow\" data-method=\"delete\" href=\"/spots/908005740\">Delete</a>\n    </div>\n  </div>\n</turbo-frame></template></turbo-stream>\n<turbo-stream action=\"update\" target=\"new_spot\"><template></template></turbo-stream>\n<turbo-stream action=\"prepend\" target=\"flash\"><template>  <div class=\"alert alert-success mt-3\" data-controller=\"removals\">\n    Spot was successfully created.\n  </div>\n</template></turbo-stream>\n"
  #
  #   assert_equal Mime[:turbo_stream], response.media_type
  #   assert_equal element, response.body
  #   assert_response :success
  #   assert_includes users(:fisherman).spots.reload, Spot.find_by(name: 'Some name')
  # end
  # rubocop:enable Layout/LineLength

  test 'as an authenticated user - should destroy as turbo' do
    user = users(:fisherman)
    sign_in user
    spot = spots(:first)
    user.spots << spot

    assert_difference 'Spot.count', -1 do
      delete spot_url(spot, format: :turbo_stream)
    end
    assert_equal Mime[:turbo_stream], response.media_type
    assert_includes response.body, 'Spot was successfully destroyed.'
    assert_response :success

    assert_not_includes users(:fisherman).spots.reload, spot
  end

  test 'as an authenticated user - should NOT create as turbo with empty name' do
    sign_in users(:fisherman)

    assert_no_difference('Spot.count') do
      post spots_url(format: :js), params: { spot: { name: '' } }
    end

    error_message = 'Name can&#39;t be blank'
    assert_includes response.body, error_message
    assert_response :unprocessable_content
  end
end
