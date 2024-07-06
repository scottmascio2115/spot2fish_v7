# frozen_string_literal: true

require 'application_system_test_case'

class SpotsTest < ApplicationSystemTestCase
  setup do
    @user1 = users(:fisherman)
    @user2 = users(:admin)
    @spot = @user1.spots.first
    @spot2 = @user2.spots.first
    login_as @user1
  end

  test 'Logged in user create and view new spot' do
    visit root_path
    assert_text 'Click here to view your spots'
    assert_text 'Alfred Your A.I. Fishing Guide'
    click_on 'Click here to view your spots'
    click_on 'New Spot'
    assert_equal spots_url, current_url
    fill_in 'Name', with: 'My fishing fix'
    fill_in 'Description', with: 'Fishing Fix Details'
    lat_input_field = find('#spot_lat')
    assert_equal '26.709552148360842', lat_input_field.value
    long_input_field = find('#spot_long')
    assert_equal '-82.26318349312675', long_input_field.value
    assert_no_text 'New Spot Form'
    click_on 'Save'
    assert_text 'Spot was successfully created.'
    assert_selector 'a', text: 'My Fishing Fix'
    assert_text 'Fishing Fix Details'
    assert_text '26.709552148360842'
    assert_text '-82.26318349312675'
    click_link 'My Fishing Fix'
    assert_selector 'a', text: 'My Fishing Fix'
    click_link 'Back to Spots'
    sleep 1
    assert_equal spots_url, current_url
  end

  test 'can only see your spots' do
    visit spots_path
    assert_selector 'a', text: @spot.name.titleize
    assert_text "#{@user1.name.titleize} Account"
    assert_no_text @spot2.name.titleize
  end

  test 'Updating a spot' do
    visit spots_path
    click_link @spot.name.titleize.to_s
    click_on "edit_spot_#{@spot.id}"
    sleep 1
    fill_in 'Name', with: 'My updated fishing spot'
    click_on 'Save'
    assert_text 'Spot was successfully updated.'
    assert_text 'My Updated Fishing Spot'
    click_on 'Back to Spots'
    sleep 1
    assert_equal spots_url, current_url
  end

  test 'Destroying a spot' do
    visit spots_path
    click_link @spot.name.titleize.to_s
    assert_text @spot.name.titleize
    click_on "edit_spot_#{@spot.id}"
    sleep 1

    click_on "Delete #{@spot.name.titleize} Fishing Spot", match: :first
    sleep 1
    assert_text 'Spot was successfully destroyed.'
    click_on 'Back to Spots'
    sleep 1
    assert_equal spots_url, current_url
    assert_no_text @spot.name
  end

  test 'Cancelling a new spot' do
    visit spots_path
    click_on 'New Spot'
    assert_text 'Create Spot: Click Google Map to Set Lat/Long'
    fill_in 'Name', with: 'My fishing spot'
    assert_no_text 'New Spot Form'
    click_on 'Cancel'
    assert_equal spots_url, current_url
    assert_no_text 'My fishing spot'
    assert_no_text 'Create Spot: Click Google Map to Set Lat/Long'
  end

  test 'When there are no spots' do
    visit spots_path
    click_link @spot.name.titleize.to_s
    sleep 1
    assert_text @spot.name.titleize
    click_on "edit_spot_#{@spot.id}"

    sleep 1
    click_on "Delete #{@spot.name.titleize} Fishing Spot", match: :first
    sleep 1
    assert_text 'Spot was successfully destroyed.'
    click_on 'Back to Spots'
    sleep 1
    assert_equal spots_url, current_url
    assert_no_text @spot.name
    assert_text "You don't have any spots yet!"
  end

  test 'as an authenticated user - should prompt me to create spot when I have none' do
    @user1.spots.destroy_all
    visit spots_url
    assert_text "You don't have any spots yet!"
  end
end
