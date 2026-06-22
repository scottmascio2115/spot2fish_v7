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
    # Dispatch the click via JS rather than Selenium's pointer click. On these
    # LitElement buttons a native pointer click intermittently fails to invoke
    # the host's click handler (so the form never submits) — worst right after a
    # Turbo navigation. el.click() calls the handler directly and still fires a
    # real bubbling click event, so Stimulus-action buttons keep working too.
    page.driver.browser.execute_script('arguments[0].click();', button.native)
  end

  private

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
    deadline = Time.now + Capybara.default_max_wait_time
    loop do
      return if yield
      raise "timed out trying to #{description}" if Time.now > deadline

      sleep 0.05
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
