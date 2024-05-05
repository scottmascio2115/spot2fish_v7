# frozen_string_literal: true

require 'application_system_test_case'

class UserSignUpTest < ApplicationSystemTestCase
  test "do it all y'all" do
    ## SIGN UP ##
    visit new_user_registration_path

    fill_in 'Email', with: 'user@example.com'
    fill_in 'Password', with: 'password'
    fill_in 'Password confirmation', with: 'password'
    check 'I Agree to Terms and Conditions and Privacy Policy'

    click_button 'Sign up'

    assert_equal spots_url, current_url
    assert_text 'Welcome! You have signed up successfully.'
    visit root_path
    click_button 'Sign Out'

    ## LOGIN ##
    click_on 'Click here to view your spots'
    fill_in 'Email', with: 'user@example.com'
    fill_in 'Password', with: 'password'
    click_button 'Log in'
    assert_text 'Signed in successfully'

    ## SPOT CREATION ##
    click_on 'New Spot'
    assert_equal spots_url, current_url
    fill_in 'Name', with: 'My fishing fix'
    lat_input_field = find('#spot_lat')
    assert_equal '26.709552148360842', lat_input_field.value
    long_input_field = find('#spot_long')
    assert_equal '-82.26318349312675', long_input_field.value
    assert_no_text 'New Spot Form'
    click_on 'Save'
    assert_text 'Spot was successfully created.'

    ## SPOT INDEX ##
    assert_selector 'a', text: 'My Fishing Fix'
    assert_text '26.709552148360842'
    assert_text '-82.26318349312675'

    ## SPOT EDIT ##
    click_on 'Add Description'
    sleep 1
    fill_in 'Description', with: 'Fishing Fix Details'
    click_on 'Save'
    assert_text 'Spot was successfully updated.'
    assert_text 'Fishing Fix Details'

    ## SPOT SHOW ##
    click_link 'My Fishing Fix'
    assert_selector 'a', text: 'My Fishing Fix'
    click_link 'Back to Spots'
    sleep 1
    assert_equal spots_url, current_url

    ## SPOT EDIT FROM SHOW ##
    click_link 'My Fishing Fix'
    sleep 1
    click_on 'Edit'
    sleep 1
    fill_in 'Description', with: 'Fishing Fix Edit Details'
    click_on 'Save'
    assert_text 'Spot was successfully updated.'
    assert_text 'Fishing Fix Edit Details'
    click_link 'Back to Spots'
    sleep 1
    assert_equal spots_url, current_url

    ## LABEL CREATE ##
    click_on 'Labels'
    assert_equal spots_url, current_url
    fill_in 'Name', with: 'Freshwater'
    fill_in 'Description', with: 'Fishing Label Details'
    assert_no_text 'New Label Form'
    click_on 'Save'
    assert_text 'Label was successfully created.'

    ## ADD LABEL TO SPOT ##
    click_on 'Add Labels', match: :first
    check("spot_labels_#{Label.find_by(name: 'Freshwater').id}")
    click_on 'Save'
    assert_text 'Spot was successfully updated.'
    assert_text 'Label was successfully created.'
    sleep 1
    assert_equal spots_url, current_url
    assert_text 'Freshwater'

    ### SORT BY LABEL ##
    select('All My Spots', from: 'sort_by')
    click_on 'Sort'
    sleep 1
    assert_text 'My Fishing Fix'
    click_link 'My Fishing Fix'
    click_link 'Back to Spots'
    sleep 1
    select('Freshwater', from: 'sort_by')
    click_on 'Sort'
    sleep 1
    assert_text 'My Fishing Fix'

    ## REMOVE LABEL TO SPOT ##
    click_link 'My Fishing Fix'
    click_on("edit_spot_#{Spot.find_by(name: 'My fishing fix').id}")
    check("spot_labels_#{Label.find_by(name: 'Freshwater').id}").click
    click_on 'Save'
    assert_text 'Spot was successfully updated.'
    click_link 'Back to Spots'
    sleep 1
    assert_equal spots_url, current_url
    assert_text 'Add Labels'

    ## Trip INDEX ##
    click_on 'My Trips'
    assert_text 'New Trip'
    assert_text "You don't have any trips yet!"
    click_on 'Create Trip'
    click_on 'Cancel'
    click_on 'New Trip'
    click_on 'Cancel'
    sleep 1
    assert_equal trips_url, current_url
    click_link 'My Spots'
    sleep 1
    assert_equal spots_url, current_url

    ## Trip CREATE ##
    click_on 'My Trips'
    assert_text 'New Trip'
    assert_text "You don't have any trips yet!"
    click_on 'Create Trip'
    fill_in 'Name', with: 'New fishing trip'
    click_on 'Save'
    sleep 1
    assert_text "Start date can't be blank and end date can't be blank"
    sleep 1
    start_datepicker_input = find('.start_date')
    start_datepicker_input.click
    find("span.flatpickr-day[aria-label='#{Date.today.strftime('%B %d, %Y')}']").click
    end_datepicker_input = find('.end_date')
    end_datepicker_input.click
    find("span.flatpickr-day[aria-label='#{Date.tomorrow.strftime('%B %d, %Y')}']").click
    click_on 'Save'
    assert_text 'Trip was successfully created.'
    click_on 'New Fishing Trip'
    assert_text 'New Fishing Trip'

    ### TRIP DELETE ##
    click_on 'Delete New Fishing Trip'
    assert_text 'Trip successfully deleted!'

    ### ADD SPOT TO TRIP ##
    click_on 'My Trips'
    click_on 'Create Trip'
    fill_in 'Name', with: 'New fishing trip'
    click_on 'Save'
    sleep 1
    assert_text "Start date can't be blank and end date can't be blank"
    sleep 1
    start_datepicker_input = find('.start_date')
    start_datepicker_input.click
    find("span.flatpickr-day[aria-label='#{Date.today.strftime('%B %d, %Y')}']").click
    end_datepicker_input = find('.end_date')
    end_datepicker_input.click
    find("span.flatpickr-day[aria-label='#{Date.tomorrow.strftime('%B %d, %Y')}']").click
    click_on 'Add Spot'
    select('My fishing fix', from: 'spots-dropdown')
    click_on 'Save'
    assert_text 'Trip was successfully created.'
    assert_text 'New Fishing Trip'
    assert_text 'My Fishing Fix'

    ### ADD COLOR TO SPOT ##
    click_on 'My Spots'
    sleep 1
    click_link 'My Fishing Fix'
    sleep 1
    click_on 'Edit'
    sleep 1
    select('Light Blue', from: 'spot_color')
    click_on 'Save'
    id = Spot.find_by_name('My fishing fix')
    element_color = find("#spot_#{id.id}").first('.card-header').native.style('background-color')
    hex = rgba_to_hex(element_color)
    assert hex, '#54B4D3'

    ### SORT BY COLOR ##
    click_on 'Back to Spots'
    select('Blue', from: 'sort_by')
    click_on 'Sort'
    sleep 1
    assert_text 'No Spots Found'
    select('Light Blue', from: 'sort_by')
    click_on 'Sort'
    sleep 1
    assert_text 'My Fishing Fix'
  end
end

def rgba_to_hex(rgba_color)
  # Parse the RGBA color string to extract individual components
  matches = rgba_color.match(/rgba\((\d+), (\d+), (\d+), ([\d.]+)\)/)
  red, green, blue, alpha = matches.captures.map(&:to_i)

  # Convert the red, green, and blue components to hexadecimal
  hex_color = "##{red.to_s(16).rjust(2, '0')}#{green.to_s(16).rjust(2, '0')}#{blue.to_s(16).rjust(2, '0')}"

  # Append the alpha channel if it's less than 1
  if alpha != 1
    alpha_hex = (alpha * 255).round.to_s(16).rjust(2, '0')
    hex_color += alpha_hex
  end

  hex_color
end
