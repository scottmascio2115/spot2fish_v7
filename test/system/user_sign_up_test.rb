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

  test 'signs-up  user in if terms of service are agreed too' do
    visit new_user_registration_path

    fill_in 'Email', with: 'user@example.com'
    fill_in 'Password', with: 'password'
    fill_in 'Password confirmation', with: 'password'
    check 'I agree to the terms of service'

    click_button 'Sign up'

    assert_equal spots_url, current_url
    assert_text 'Welcome! You have signed up successfully.'
  end
end
