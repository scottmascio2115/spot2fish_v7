# frozen_string_literal: true

require 'application_system_test_case'

class UsersLabelsTest < ApplicationSystemTestCase
  setup do
    @user1 = users(:fisherman)
    @user2 = users(:admin)
    @spot = @user1.spots.first
    @spot2 = @user2.spots.first
    login_as @user1
  end

  test 'Logged in user create new label' do
    visit root_path
    click_on 'Click here to view your spots'
    click_on 'Labels'
    assert_equal spots_url, current_url
    fill_in 'Name', with: 'Freshwater'
    fill_in 'Description', with: 'Fishing Label Details'
    assert_no_text 'New Label Form'
    click_on 'Save'
    assert_text 'Label was successfully created.'
    click_on 'Labels'
    assert_text 'Delete Freshwater Label'
    click_on 'Delete Freshwater Label'
    assert_text 'Label was successfully destroyed.'
  end

  test 'Logged in user create new label without a name' do
    visit root_path
    click_on 'Click here to view your spots'
    click_on 'Labels'
    assert_equal spots_url, current_url
    fill_in 'Description', with: 'Fishing Label Details'
    assert_no_text 'New Label Form'
    click_on 'Save'
    assert_text 'Name can\'t be blank'
  end
end
