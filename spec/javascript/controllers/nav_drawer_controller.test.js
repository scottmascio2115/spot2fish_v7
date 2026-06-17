import { describe, it, expect, afterEach, beforeEach } from "vitest"
import NavDrawerController from "../../../app/javascript/controllers/nav_drawer_controller.js"
import { mount, teardown, flush } from "../test_helper.js"

const HTML = `
  <header data-controller="nav-drawer">
    <button id="toggle" data-action="click->nav-drawer#open"
            data-nav-drawer-target="toggle" aria-expanded="false"></button>
    <div id="scrim" data-nav-drawer-target="scrim"
         data-action="click->nav-drawer#close" hidden></div>
    <nav id="drawer" class="m3-nav-drawer" data-nav-drawer-target="drawer" aria-hidden="true">
      <a href="/spots">Spots</a>
    </nav>
  </header>
`

describe("nav_drawer_controller", () => {
  let controller, drawer, scrim, toggle

  beforeEach(async () => {
    ({ controller } = await mount("nav-drawer", NavDrawerController, HTML))
    drawer = document.getElementById("drawer")
    scrim = document.getElementById("scrim")
    toggle = document.getElementById("toggle")
  })

  afterEach(() => {
    document.body.style.overflow = ""
    teardown()
  })

  it("opens: reveals the drawer + scrim, sets aria, locks scroll", () => {
    toggle.click()

    expect(drawer.classList.contains("is-open")).toBe(true)
    expect(scrim.hidden).toBe(false)
    expect(drawer.getAttribute("aria-hidden")).toBe("false")
    expect(toggle.getAttribute("aria-expanded")).toBe("true")
    expect(document.body.style.overflow).toBe("hidden")
  })

  it("closes from the scrim and restores state", () => {
    controller.open()
    scrim.click()

    expect(drawer.classList.contains("is-open")).toBe(false)
    expect(scrim.hidden).toBe(true)
    expect(drawer.getAttribute("aria-hidden")).toBe("true")
    expect(toggle.getAttribute("aria-expanded")).toBe("false")
    expect(document.body.style.overflow).toBe("")
  })

  it("closes on the Escape key", () => {
    controller.open()
    document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }))

    expect(drawer.classList.contains("is-open")).toBe(false)
  })

  it("closes on Turbo navigation", () => {
    controller.open()
    document.dispatchEvent(new CustomEvent("turbo:before-visit"))

    expect(drawer.classList.contains("is-open")).toBe(false)
  })

  it("removes its global listeners on disconnect", async () => {
    controller.open()
    teardown() // disconnects the controller
    await flush()

    // Escape after disconnect must not throw or touch a torn-down element.
    expect(() =>
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }))
    ).not.toThrow()
  })
})
