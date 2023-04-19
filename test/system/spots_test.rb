require "application_system_test_case"

class SpotsTest < ApplicationSystemTestCase
  test "Creating a new spot" do
    # When we visit the Spots#index page
    # we expect to see a title with the text "Spots"
    visit spots_path
    assert_selector "h1", text: "Spots"

    # When we click on the link with the text "New spot"
    # we expect to land on a page with the title "New spot"
    click_on "New spot"
    assert_selector "h1", text: "New spot"

    # When we fill in the name input with "My fishing spot"
    # and we click on "Create spot"
    fill_in "Name", with: "My fishing spot"
    click_on "Create spot"

    # We expect to be back on the page with the title "Spots"
    # and to see our "My fishing spot" added to the list
    assert_selector "h1", text: "Spots"
    assert_text "My fishing spot"
  end
end
