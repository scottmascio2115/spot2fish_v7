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

  # Drives the searchable combobox (md_combobox): types the option label into the
  # search box (which filters the list) and clicks the matching option, just like
  # a user. `locator` is the hidden field id (e.g. 'catch_fish_id').
  def select_combobox(locator, label:)
    hidden = find_md(locator)
    combobox = hidden.find(:xpath, "./ancestor::div[contains(concat(' ', @class, ' '), ' m3-combobox ')]")
    input = combobox.find("md-outlined-text-field[data-combobox-target='input']", visible: :all)
    set_value(input, label)
    combobox.find("li[role='option']", exact_text: label).click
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
    button = find('md-filled-button', text: text, match: :first)
    await_upgrade(button)
    page.driver.browser.execute_script(SUBMIT_OR_CLICK_JS, button.native)
  end

  private

  # Submit-aware activation for @material/web buttons. For a form-associated
  # submit button we call form.requestSubmit(): it runs native validation and
  # fires the `submit` event Turbo listens for, independent of the LitElement's
  # internal click->submit plumbing (which intermittently no-ops right after a
  # Turbo navigation, leaving the form silently unsubmitted). The custom element
  # can't be passed as requestSubmit's submitter (it's not a native submit
  # button), so we submit without one — fine for these single-submit forms.
  # Non-form or type="button" buttons keep el.click() so Stimulus-action buttons
  # still work.
  SUBMIT_OR_CLICK_JS = <<~JS
    const el = arguments[0];
    if (el.form && el.type !== 'button') { el.form.requestSubmit(); }
    else { el.click(); }
  JS
  private_constant :SUBMIT_OR_CLICK_JS

  # Sets the property, dispatches events, then reports whether the value has
  # reached the *form* (not just the element). Returns true only once the form
  # would actually submit it — see assign_property for why that matters.
  ASSIGN_JS = <<~JS
    const el = arguments[0], prop = arguments[1], val = arguments[2], events = arguments[3];
    el[prop] = val;
    events.forEach((name) => el.dispatchEvent(new Event(name, { bubbles: true })));
    if (el[prop] !== val) return false;
    if (!el.form || !el.name) return true; // plain input / not form-associated
    const submitted = new FormData(el.form);
    if (typeof val === 'boolean') return submitted.getAll(el.name).includes(el.value) === val; // tolerant of Rails' hidden companion field
    return submitted.get(el.name) === val;
  JS
  private_constant :ASSIGN_JS

  def set_checkbox(name, value, checked)
    el = find("md-checkbox[name='#{name}'][value='#{value}']", visible: :all)
    assign_property(el, 'checked', checked, %w[change])
  end

  def set_value(element, value)
    assign_property(element, 'value', value.to_s, %w[input change])
  end

  # Assign a property on an @material/web element and confirm it reached the form.
  # These are LitElements that (a) are defined asynchronously by the esbuild
  # bundle and (b) sync their value into the form's submission data (via
  # ElementInternals) only on their async render — so a value set on a not-yet-
  # upgraded or not-yet-rendered element is silently dropped, and under load the
  # form submits empty (required fields then block submission entirely). Wait for
  # the upgrade, then re-apply until FormData proves the value will be submitted.
  def assign_property(element, property, value, events)
    await_upgrade(element)
    wait_until("set #{property} on <#{element.tag_name}>") do
      page.driver.browser.execute_script(ASSIGN_JS, element.native, property, value, events)
    end
  end

  def await_upgrade(element)
    return unless element.tag_name.include?('-')

    wait_until("define custom element <#{element.tag_name}>") do
      page.evaluate_script('!!(window.customElements && customElements.get(arguments[0].localName))', element)
    end
    page.execute_script('customElements.upgrade(arguments[0]);', element)
  end

  def wait_until(description)
    deadline = Time.zone.now + Capybara.default_max_wait_time
    loop do
      return if yield
      raise "timed out trying to #{description}" if Time.zone.now > deadline

      sleep 0.05 # sleep-ok: poll interval of a bounded wait for a condition
    end
  end

  def find_md(locator)
    selector = locator.to_s.match?(/[\s\[\].#>]/) ? locator : "##{locator}"
    find(selector, visible: :all)
  end
end

RSpec.configure do |config|
  config.include MaterialFormHelpers, type: :system
end
