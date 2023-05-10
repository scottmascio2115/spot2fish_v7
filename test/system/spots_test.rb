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

  test 'Going to root path' do
    visit spots_path
    click_on(class: 'navbar-brand')
    assert_text 'Spot2fish Free Fishing Spot Management App.'
  end

  test 'User name is shown in nav when logged in' do
    visit root_path

    assert_selector 'nav a', text: @user1.name
  end

  test 'Index of spots' do
    visit spots_path
    assert_selector 'h1', text: 'Spots'
  end

  test 'can only see your spots' do
    visit spots_path
    assert_selector 'h1', text: 'Spots'
    assert_text @spot.name
    assert_text @user1.name
    assert_no_text @spot2.name
  end

  test 'Showing spot' do
    visit spots_path
    click_link @spot.name

    assert_selector 'a', text: @spot.name
  end

  test 'Creating a new spot' do
    visit spots_path
    assert_selector 'h1', text: 'Spots'

    click_on 'New spot'
    fill_in 'Name', with: 'My fishing spot'
    assert_no_text 'New Spot'
    click_on 'Save'
    assert_selector 'a', text: 'My fishing spot'
  end

  test 'Updating a spot' do
    visit spots_path
    assert_selector 'h1', text: 'Spots'

    click_on 'Edit', match: :first
    fill_in 'Name', with: 'My updated fishing spot'
    assert_no_text 'Edit Spot'
    click_on 'Save'
    assert_text 'My updated fishing spot'
    assert_no_text 'Edit spot'
  end

  test 'Destroying a spot' do
    visit spots_path
    assert_text @spot.name

    click_on 'Delete', match: :first
    assert_no_text @spot.name
  end

  test 'When there are no spots' do
    visit spots_path
    assert_text @spot.name

    click_on 'Delete', match: :first
    assert_no_text @spot.name

    assert_text "You don't have any spots yet!"
  end

  test 'as an authenticated user - should prompt me to create spot when I have none' do
    @user1.spots.destroy_all

    get spots_url
    assert_text "You don't have any spots yet!"
  end

  test 'Cancelling a new spot' do
    visit spots_path
    assert_selector 'h1', text: 'Spots'

    click_on 'New spot'
    fill_in 'Name', with: 'My fishing spot'
    assert_no_text 'New Spot'
    click_on 'Cancel'
    assert_no_text 'My fishing spot'
    assert_no_text 'Create spot'
  end
end
