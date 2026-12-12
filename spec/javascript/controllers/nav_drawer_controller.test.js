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
    expect(drawer.inert).toBe(false)
    expect(toggle.getAttribute("aria-expanded")).toBe("true")
    expect(document.body.style.overflow).toBe("hidden")
  })

  it("closes from the scrim and restores state", () => {
    controller.open()
    scrim.click()

    expect(drawer.classList.contains("is-open")).toBe(false)
    expect(scrim.hidden).toBe(true)
    expect(drawer.getAttribute("aria-hidden")).toBe("true")
    // Closed and off screen, its links must not take keyboard focus.
    expect(drawer.inert).toBe(true)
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

describe("nav_drawer_controller focus, guards and teardown", () => {
  let controller, element, drawer, scrim

  const setup = async (html = HTML) => {
    ;({ controller, element } = await mount("nav-drawer", NavDrawerController, html))
    drawer = document.getElementById("drawer")
    scrim = document.getElementById("scrim")
  }

  beforeEach(() => {
    // teardown() stops the Stimulus application, which does not disconnect its
    // controllers, so a drawer an earlier test left open still listens on
    // document. Close any such drawer so it cannot touch the scroll lock here.
    document.dispatchEvent(new CustomEvent("turbo:before-visit"))
  })

  afterEach(async () => {
    // Detach first so this controller really disconnects and drops its listeners.
    element.remove()
    await flush()
    document.body.style.overflow = ""
    teardown()
  })

  it("moves focus to the first link in the drawer when it opens", async () => {
    await setup()

    controller.open()

    expect(document.activeElement).toBe(drawer.querySelector("a"))
  })

  it("stays open for keys other than Escape", async () => {
    await setup()
    controller.open()

    document.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter" }))
    document.dispatchEvent(new KeyboardEvent("keydown", { key: "Tab" }))

    expect(drawer.classList.contains("is-open")).toBe(true)
    expect(document.body.style.overflow).toBe("hidden")
  })

  it("a Turbo visit while closed does not release a scroll lock the drawer never took", async () => {
    await setup()
    document.body.style.overflow = "hidden" // e.g. an open dialog owns the lock
    scrim.hidden = false

    document.dispatchEvent(new CustomEvent("turbo:before-visit"))
    document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }))

    expect(document.body.style.overflow).toBe("hidden")
    expect(scrim.hidden).toBe(false)
  })

  it("opens and closes without a toggle button or anything focusable inside", async () => {
    await setup(`
      <header data-controller="nav-drawer">
        <div id="scrim" data-nav-drawer-target="scrim" hidden></div>
        <nav id="drawer" data-nav-drawer-target="drawer" aria-hidden="true"><p>Empty</p></nav>
      </header>
    `)
    const focusedBefore = document.activeElement

    controller.open()
    expect(drawer.classList.contains("is-open")).toBe(true)
    expect(drawer.getAttribute("aria-hidden")).toBe("false")
    expect(scrim.hidden).toBe(false)
    expect(document.activeElement).toBe(focusedBefore)

    controller.close()
    expect(drawer.classList.contains("is-open")).toBe(false)
    expect(drawer.getAttribute("aria-hidden")).toBe("true")
    expect(scrim.hidden).toBe(true)
    expect(document.body.style.overflow).toBe("")
  })

  it("releases the scroll lock and its document listeners when removed while open", async () => {
    await setup()
    controller.open()
    expect(document.body.style.overflow).toBe("hidden")

    element.remove()
    await flush()

    // The next page must be scrollable even though the drawer never closed.
    expect(document.body.style.overflow).toBe("")

    // A leaked listener would still run close() against the detached drawer.
    document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }))
    document.dispatchEvent(new CustomEvent("turbo:before-visit"))
    expect(drawer.classList.contains("is-open")).toBe(true)
  })
})
