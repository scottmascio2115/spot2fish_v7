# frozen_string_literal: true

require 'application_system_test_case'

class UserSignUpTest < ApplicationSystemTestCase
  test 'displays an error message if terms of service are not agreed' do
    visit new_user_registration_path

    fill_in 'Email', with: 'user@example.com'
    fill_in 'Password', with: 'password'
    fill_in 'Password confirmation', with: 'password'

    # Do not check the "Agreed to terms of service" checkbox

    click_button 'Sign up'

    assert_text 'Agreed to terms must be accepted'
  end

  test 'User name is shown in nav when logged in on the spots page' do
    @user1 = users(:fisherman)
    login_as @user1
    visit spots_path
    assert_selector 'nav a', text: "#{@user1.name.titleize} Account"
  end

  test 'signs-up user and then sign in user if terms of service are agreed too' do
    visit new_user_registration_path

    fill_in 'Email', with: 'user@example.com'
    fill_in 'Password', with: 'password'
    fill_in 'Password confirmation', with: 'password'
    check 'I Agree to Terms and Conditions and Privacy Policy'

    click_button 'Sign up'

    assert_equal spots_url, current_url
    assert_text 'Welcome! You have signed up successfully.'
    visit root_path
    # click_button 'Sign Out'
    # click_on 'Click here to view your spots'
    # fill_in 'Email', with: 'user@example.com'
    # fill_in 'Password', with: 'password'
    # click_button 'Log in'
    # assert_text 'Signed in successfully'
    click_on 'User Account'
    fill_in 'Password', with: 'password1'
    fill_in 'Password confirmation', with: 'password3'
    fill_in 'Current password', with: 'password3'
    click_on 'Update'
    assert_text 'Current password is invalid'
  end

  test 'signs-up user and then sign in user with wrong password' do
    visit new_user_registration_path

    fill_in 'Email', with: 'user@example.com'
    fill_in 'Password', with: 'password'
    fill_in 'Password confirmation', with: 'password'
    check 'I Agree to Terms and Conditions and Privacy Policy'

    click_button 'Sign up'

    assert_equal spots_url, current_url
    assert_text 'Welcome! You have signed up successfully.'
    visit root_path
    # click_button 'Sign Out'
    # click_on 'Click here to view your spots'
    # sleep 1
    # fill_in 'Email', with: 'user@example.com'
    # fill_in 'Password', with: 'password123'
    # click_button 'Log in'
    # assert_text 'Invalid Email or password.'
  end
end
