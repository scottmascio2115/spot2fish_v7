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

    assert_text 'Agreed to terms of service should be selected/True'
  end
end
