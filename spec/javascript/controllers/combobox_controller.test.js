import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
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

describe("combobox_controller keyboard and selection edge cases", () => {
  let element, controller, input, hidden, list

  beforeEach(async () => {
    ;({ element, controller } = await mount("combobox", ComboboxController, html()))
    input = element.querySelector("[data-combobox-target='input']")
    hidden = element.querySelector("[data-combobox-target='value']")
    list = element.querySelector("[data-combobox-target='list']")
  })
  afterEach(() => teardown())

  const options = () => Array.from(list.querySelectorAll("[role='option']"))
  const active = () => options().filter((o) => o.classList.contains("is-active")).map((o) => o.dataset.label)
  const type = (value) => {
    input.value = value
    input.dispatchEvent(new Event("input", { bubbles: true }))
  }
  const press = (key) => {
    const event = new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true })
    input.dispatchEvent(event)
    return event
  }

  it("ArrowDown opens a closed list and highlights the first option for assistive tech", () => {
    expect(list.hidden).toBe(true)

    const event = press("ArrowDown")

    expect(event.defaultPrevented).toBe(true) // caret must not jump in the text field
    expect(list.hidden).toBe(false)
    expect(active()).toEqual(["Largemouth Bass"])
    expect(input.getAttribute("aria-activedescendant")).toBe("opt-1")
  })

  it("ArrowUp from the first option wraps to the last, and Enter selects it", () => {
    press("ArrowDown")
    const up = press("ArrowUp")

    expect(up.defaultPrevented).toBe(true)
    expect(active()).toEqual(["Walleye"])
    expect(input.getAttribute("aria-activedescendant")).toBe("opt-3")

    press("Enter")
    expect(hidden.value).toBe("3")
    expect(input.value).toBe("Walleye")
  })

  it("ArrowUp with nothing highlighted yet goes to the last option", () => {
    press("ArrowUp")

    expect(active()).toEqual(["Walleye"])
    expect(input.getAttribute("aria-activedescendant")).toBe("opt-3")
  })

  it("ArrowDown from the last option wraps back to the first", () => {
    press("ArrowDown")
    press("ArrowDown")
    press("ArrowDown")
    press("ArrowDown")

    expect(active()).toEqual(["Largemouth Bass"])
  })

  it("arrow keys only walk the options that survive the filter", () => {
    type("bass")
    press("ArrowDown")
    press("ArrowDown")
    press("ArrowDown") // wraps within the two matches, never reaching Walleye

    expect(active()).toEqual(["Largemouth Bass"])
  })

  it("Enter with nothing highlighted leaves the value alone and lets the form submit", () => {
    type("bass")

    const enter = press("Enter")

    expect(enter.defaultPrevented).toBe(false)
    expect(hidden.value).toBe("")
    expect(input.value).toBe("bass")
  })

  it("arrow keys highlight nothing when the filter matches no option", () => {
    type("zzz")
    press("ArrowDown")
    press("ArrowUp")

    expect(active()).toEqual([])
    expect(input.hasAttribute("aria-activedescendant")).toBe(false)
    expect(press("Enter").defaultPrevented).toBe(false)
    expect(hidden.value).toBe("")
  })

  it("retyping clears the highlight so Enter cannot pick a stale option", () => {
    press("ArrowDown")
    expect(input.getAttribute("aria-activedescendant")).toBe("opt-1")

    type("wall")

    expect(options().filter((o) => !o.hidden && o.classList.contains("is-active"))).toEqual([])
    expect(input.hasAttribute("aria-activedescendant")).toBe(false)
    expect(press("Enter").defaultPrevented).toBe(false)
    expect(hidden.value).toBe("")
  })

  it("an option without an id yields an empty aria-activedescendant instead of 'undefined'", () => {
    options()[0].removeAttribute("id")

    press("ArrowDown")

    expect(input.getAttribute("aria-activedescendant")).toBe("")
  })

  it("selecting marks exactly one option selected and announces the change on the hidden field", () => {
    const changed = vi.fn()
    element.addEventListener("change", changed)

    options()[0].click()
    options()[2].click()

    expect(options().map((o) => o.getAttribute("aria-selected"))).toEqual(["false", "false", "true"])
    expect(options().map((o) => o.classList.contains("is-selected"))).toEqual([false, false, true])
    expect(changed).toHaveBeenCalledTimes(2)
    expect(changed.mock.calls[1][0].target).toBe(hidden)
  })

  it("committing no option is a no-op: nothing selected, no change event", () => {
    const changed = vi.fn()
    element.addEventListener("change", changed)
    type("bass")

    controller.commit(undefined)

    expect(hidden.value).toBe("")
    expect(list.hidden).toBe(false)
    expect(changed).not.toHaveBeenCalled()
  })

  it("stops listening for outside clicks once removed from the page", async () => {
    type("bass")
    element.remove()
    await flush()

    document.body.dispatchEvent(new MouseEvent("click", { bubbles: true }))

    // A leaked document listener would still close the detached list.
    expect(list.hidden).toBe(false)
  })
})

describe("combobox_controller with a stale preset value", () => {
  afterEach(() => teardown())

  it("leaves the text field blank when the saved id matches no option", async () => {
    const { element } = await mount("combobox", ComboboxController, html("99", ""))

    expect(element.querySelector("[data-combobox-target='input']").value).toBe("")
    // The stored id is kept as-is; only an explicit pick replaces it.
    expect(element.querySelector("[data-combobox-target='value']").value).toBe("99")
  })
})

// S2F-100: "Your usual" on top, then "All species". Headings are not options.
describe("combobox_controller with group headings", () => {
  const grouped = `
    <div data-controller="combobox">
      <input type="hidden" data-combobox-target="value" value="">
      <input type="text" role="combobox" aria-expanded="false" value=""
             data-combobox-target="input"
             data-action="input->combobox#filter focus->combobox#open keydown->combobox#navigate">
      <ul data-combobox-target="list" hidden role="listbox">
        <li role="presentation" class="m3-combobox__group">Your usual</li>
        <li id="opt-3" role="option" data-value="3" data-label="Walleye">Walleye</li>
        <li id="opt-2" role="option" data-value="2" data-label="Smallmouth Bass">Smallmouth Bass</li>
        <li role="presentation" class="m3-combobox__group">All species</li>
        <li id="opt-1" role="option" data-value="1" data-label="Largemouth Bass">Largemouth Bass</li>
        <li id="opt-4" role="option" data-value="4" data-label="Yellow Perch">Yellow Perch</li>
      </ul>
    </div>
  `
  let element, current, input, hidden, list

  beforeEach(async () => {
    ;({ element, controller: current } = await mount("combobox", ComboboxController, grouped))
    input = element.querySelector("[data-combobox-target='input']")
    hidden = element.querySelector("[data-combobox-target='value']")
    list = element.querySelector("[data-combobox-target='list']")
  })
  afterEach(() => teardown())

  const headings = () => Array.from(list.querySelectorAll(".m3-combobox__group"))
  const shownHeadings = () => headings().filter((h) => !h.hidden).map((h) => h.textContent)
  const active = () => Array.from(list.querySelectorAll(".is-active")).map((o) => o.dataset.label)
  const type = (value) => {
    input.value = value
    input.dispatchEvent(new Event("input", { bubbles: true }))
  }
  const press = (key) => input.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))

  it("filter hides a group heading with no visible options", () => {
    type("walleye")
    expect(shownHeadings()).toEqual(["Your usual"])

    type("largemouth")
    expect(shownHeadings()).toEqual(["All species"])

    type("bass")
    expect(shownHeadings()).toEqual(["Your usual", "All species"])

    type("zzz")
    expect(shownHeadings()).toEqual([])

    type("")
    expect(shownHeadings()).toEqual(["Your usual", "All species"])
  })

  it("arrow keys skip group headings", () => {
    press("ArrowDown")
    expect(active()).toEqual(["Walleye"])
    press("ArrowDown")
    press("ArrowDown")
    expect(active()).toEqual(["Largemouth Bass"])
    press("ArrowUp")
    press("ArrowUp")
    press("ArrowUp")
    expect(active()).toEqual(["Yellow Perch"])
    press("Enter")
    expect(hidden.value).toBe("4")
    expect(headings().every((h) => !h.classList.contains("is-active"))).toBe(true)
  })

  it("clear empties the field, takes the mark off the option and offers every option again", () => {
    type("walleye")
    press("ArrowDown")
    press("Enter")
    expect(hidden.value).toBe("3")

    const changes = []
    hidden.addEventListener("change", () => changes.push(hidden.value))
    current.clear()
    expect([hidden.value, input.value, list.hidden]).toEqual(["", "", true])
    expect(list.querySelector(".is-selected, .is-active, [aria-selected=true]")).toBeNull()
    expect(list.querySelector("li[hidden]")).toBeNull()
    expect(changes).toEqual([""])
  })
})
