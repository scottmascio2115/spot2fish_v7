import { describe, it, expect, afterEach, beforeEach } from "vitest"
import ThemeController from "../../../app/javascript/controllers/theme_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `
  <button data-controller="theme" data-action="click->theme#toggle">
    <span data-theme-target="icon">dark_mode</span>
  </button>
`

describe("theme_controller", () => {
  let controller, element, icon

  beforeEach(async () => {
    delete document.documentElement.dataset.theme
    localStorage.clear()
    ;({ controller, element } = await mount("theme", ThemeController, HTML))
    icon = element.querySelector("[data-theme-target='icon']")
  })

  afterEach(() => {
    delete document.documentElement.dataset.theme
    localStorage.clear()
    teardown()
  })

  it("shows the dark_mode icon when the page is light on connect", () => {
    expect(icon.textContent).toBe("dark_mode")
  })

  it("toggles to dark: sets the attribute, persists, and flips the icon", () => {
    element.click()

    expect(document.documentElement.dataset.theme).toBe("dark")
    expect(localStorage.getItem("theme")).toBe("dark")
    expect(icon.textContent).toBe("light_mode")
  })

  it("toggles back to light", () => {
    element.click() // dark
    element.click() // light

    expect(document.documentElement.dataset.theme).toBeUndefined()
    expect(localStorage.getItem("theme")).toBe("light")
    expect(icon.textContent).toBe("dark_mode")
  })
})
