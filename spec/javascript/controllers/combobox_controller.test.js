import { describe, it, expect, afterEach, beforeEach } from "vitest"
import ComboboxController from "../../../app/javascript/controllers/combobox_controller.js"
import { mount, teardown, flush } from "../test_helper.js"

const optionsMarkup = `
  <ul data-combobox-target="list" hidden role="listbox">
    <li id="opt-1" role="option" data-value="1" data-label="Largemouth Bass" data-action="click->combobox#select">Largemouth Bass</li>
    <li id="opt-2" role="option" data-value="2" data-label="Smallmouth Bass" data-action="click->combobox#select">Smallmouth Bass</li>
    <li id="opt-3" role="option" data-value="3" data-label="Walleye" data-action="click->combobox#select">Walleye</li>
  </ul>
`

const html = (hiddenValue = "", inputValue = "") => `
  <div data-controller="combobox">
    <input type="hidden" data-combobox-target="value" value="${hiddenValue}">
    <input type="text" role="combobox" aria-expanded="false" value="${inputValue}"
           data-combobox-target="input"
           data-action="input->combobox#filter focus->combobox#open keydown->combobox#navigate">
    ${optionsMarkup}
  </div>
`

describe("combobox_controller", () => {
  let element, input, hidden, list

  async function setup(hiddenValue, inputValue) {
    ;({ element } = await mount("combobox", ComboboxController, html(hiddenValue, inputValue)))
    input = element.querySelector("[data-combobox-target='input']")
    hidden = element.querySelector("[data-combobox-target='value']")
    list = element.querySelector("[data-combobox-target='list']")
  }

  const options = () => Array.from(list.querySelectorAll("[role='option']"))
  const visible = () => options().filter((o) => !o.hidden)
  const type = (value) => {
    input.value = value
    input.dispatchEvent(new Event("input", { bubbles: true }))
  }
  const press = (key) => input.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true }))

  beforeEach(() => setup())
  afterEach(() => teardown())

  it("filters options to substring matches and opens the list", () => {
    type("bass")
    expect(list.hidden).toBe(false)
    expect(visible().map((o) => o.dataset.label)).toEqual(["Largemouth Bass", "Smallmouth Bass"])
    expect(input.getAttribute("aria-expanded")).toBe("true")
  })

  it("matches case-insensitively", () => {
    type("WALL")
    expect(visible().map((o) => o.dataset.label)).toEqual(["Walleye"])
  })

  it("clicking an option commits its value and closes the list", () => {
    type("wall")
    visible()[0].click()
    expect(hidden.value).toBe("3")
    expect(input.value).toBe("Walleye")
    expect(list.hidden).toBe(true)
  })

  it("ArrowDown + Enter selects the active option", () => {
    type("bass")
    press("ArrowDown")
    press("Enter")
    expect(hidden.value).toBe("1")
    expect(input.value).toBe("Largemouth Bass")
  })

  it("Escape closes the list", () => {
    type("bass")
    expect(list.hidden).toBe(false)
    press("Escape")
    expect(list.hidden).toBe(true)
  })

  it("clicking outside the combobox closes the list", () => {
    type("bass")
    document.body.dispatchEvent(new MouseEvent("click", { bubbles: true }))
    expect(list.hidden).toBe(true)
  })

  it("initializes the input text from a preset value (edit case)", async () => {
    teardown()
    await setup("2", "")
    expect(input.value).toBe("Smallmouth Bass")
  })

  it("does not clobber a server-rendered input label on connect", async () => {
    teardown()
    await setup("2", "Smallmouth Bass")
    await flush()
    expect(input.value).toBe("Smallmouth Bass")
  })
})
