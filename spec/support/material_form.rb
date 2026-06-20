# frozen_string_literal: true

# Helpers for driving @material/web custom-element form controls in system
# specs. These elements (<md-outlined-text-field>, <md-outlined-select>,
# <md-checkbox>, <md-filled-button>) are form-associated custom elements, so we
# set their JS `.value`/`.checked` property (which mirrors into the submitted
# form data via ElementInternals) and dispatch input/change events so Stimulus
# controllers react as they would for a real user.
#
# Only usable under a JS driver (js: true). Locators are the Rails field id
# (e.g. 'spot_name') or any CSS selector.
module MaterialFormHelpers
  def fill_in_md(locator, with:)
    el = find_md(locator)
    set_value(el, with)
  end

  # Selects an option by its underlying value (e.g. a record id). The visible
  # <md-select-option> headline text is not the value.
  def select_md(locator, value:)
    el = find_md(locator)
    set_value(el, value)
  end

  # Checkboxes carry no id (the form builder omits it), so target by name +
  # value — e.g. check_md("user[agreed_to_terms]", "1").
  def check_md(name, value)
    set_checkbox(name, value, true)
  end

  def uncheck_md(name, value)
    set_checkbox(name, value, false)
  end

  def click_md_button(text)
    find('md-filled-button', text: text, match: :first).click
  end

  private

  def set_checkbox(name, value, checked)
    el = find("md-checkbox[name='#{name}'][value='#{value}']", visible: :all)
    page.execute_script(<<~JS, el, checked)
      const el = arguments[0];
      el.checked = arguments[1];
      el.dispatchEvent(new Event('change', { bubbles: true }));
    JS
  end

  def set_value(el, value)
    page.execute_script(<<~JS, el, value.to_s)
      const el = arguments[0];
      el.value = arguments[1];
      el.dispatchEvent(new Event('input', { bubbles: true }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
    JS
  end

  def find_md(locator)
    selector = locator.to_s.match?(/[\s\[\].#>]/) ? locator : "##{locator}"
    find(selector, visible: :all)
  end
end

RSpec.configure do |config|
  config.include MaterialFormHelpers, type: :system
end
