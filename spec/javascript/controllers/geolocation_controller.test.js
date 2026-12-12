import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import GeolocationController from "../../../app/javascript/controllers/geolocation_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `
  <div data-controller="geolocation" data-geolocation-url-value="/discover">
    <button data-geolocation-target="button" data-action="click->geolocation#locate">Near me</button>
  </div>
`

function setGeolocation(value) {
  Object.defineProperty(navigator, "geolocation", { value, configurable: true })
}

describe("geolocation_controller", () => {
  let element, button, assignSpy

  beforeEach(async () => {
    assignSpy = vi.fn()
    // window.location.assign isn't configurable in jsdom, so stub the whole object.
    vi.stubGlobal("location", { origin: "http://localhost", assign: assignSpy })
    ;({ element } = await mount("geolocation", GeolocationController, HTML))
    button = element.querySelector("[data-geolocation-target='button']")
  })

  afterEach(() => {
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    teardown()
  })

  it("redirects to the URL with lat/lng when permission is granted", () => {
    setGeolocation({
      getCurrentPosition: (success) =>
        success({ coords: { latitude: 27.7, longitude: -82.6 } }),
    })

    button.click()

    expect(assignSpy).toHaveBeenCalledTimes(1)
    const url = new URL(assignSpy.mock.calls[0][0])
    expect(url.pathname).toBe("/discover")
    expect(url.searchParams.get("lat")).toBe("27.7")
    expect(url.searchParams.get("lng")).toBe("-82.6")
  })

  it("restores the button and does not redirect when permission is denied", () => {
    setGeolocation({
      getCurrentPosition: (_success, error) => error(new Error("denied")),
    })

    button.click()

    expect(assignSpy).not.toHaveBeenCalled()
    expect(button.disabled).toBe(false)
  })

  it("does nothing when geolocation is unavailable", () => {
    setGeolocation(undefined)

    expect(() => button.click()).not.toThrow()
    expect(assignSpy).not.toHaveBeenCalled()
  })

  it("stands down when the native bridge advertises the geolocation component", () => {
    const getCurrentPosition = vi.fn()
    setGeolocation({ getCurrentPosition })
    Object.defineProperty(navigator, "userAgent", {
      value: "Spot2Fish iOS/1.0; Turbo Native iOS; bridge-components: [geolocation map-picker]",
      configurable: true,
    })

    button.click()

    expect(getCurrentPosition).not.toHaveBeenCalled()
    expect(assignSpy).not.toHaveBeenCalled()
  })
})

// Web side of the "Mark Spot" FAB: browser fix → POST /spots/quick. Mirrors
// bridge/geolocation_controller #mark, minus the "Open Settings" choice (no
// browser equivalent).
const MARK_HTML = `
  <div data-controller="geolocation"
       data-geolocation-quick-url-value="/spots/quick"
       data-geolocation-new-spot-url-value="/spots/new">
    <button data-geolocation-target="button" data-action="click->geolocation#mark">Mark Spot</button>
  </div>
`

describe("geolocation_controller #mark", () => {
  let element, button, assignSpy, submitSpy, csrfMeta

  beforeEach(async () => {
    // Earlier tests redefine navigator.userAgent to the bridge-advertising UA
    // and jsdom keeps it; reset to a plain web UA so #mark doesn't stand down.
    Object.defineProperty(navigator, "userAgent", {
      value: "Mozilla/5.0 (jsdom)",
      configurable: true,
    })

    csrfMeta = document.createElement("meta")
    csrfMeta.name = "csrf-token"
    csrfMeta.content = "test-csrf-token"
    document.head.appendChild(csrfMeta)

    assignSpy = vi.fn()
    vi.stubGlobal("location", { origin: "http://localhost", assign: assignSpy })
    submitSpy = vi
      .spyOn(HTMLFormElement.prototype, "requestSubmit")
      .mockImplementation(() => {})
    // jsdom implements <dialog> but showModal/close support varies; stub them.
    HTMLDialogElement.prototype.showModal = vi.fn(function () {
      this.setAttribute("open", "")
    })
    HTMLDialogElement.prototype.close = vi.fn(function () {
      this.removeAttribute("open")
      this.dispatchEvent(new Event("close"))
    })
    ;({ element } = await mount("geolocation", GeolocationController, MARK_HTML))
    button = element.querySelector("button")
  })

  afterEach(() => {
    csrfMeta.remove()
    document
      .querySelectorAll(".m3-location-dialog, form[action$='/spots/quick']")
      .forEach((n) => n.remove())
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    teardown()
  })

  it("POSTs the coordinates to /spots/quick when the browser returns a fix", () => {
    setGeolocation({
      getCurrentPosition: (success) =>
        success({ coords: { latitude: 28.1, longitude: -80.6 } }),
    })

    button.click()

    expect(submitSpy).toHaveBeenCalled()
    const form = document.querySelector("form[action$='/spots/quick']")
    expect(form).not.toBeNull()
    expect(form.method).toBe("post")
    expect(form.querySelector("input[name='lat']").value).toBe("28.1")
    expect(form.querySelector("input[name='long']").value).toBe("-80.6")
    expect(form.querySelector("input[name='authenticity_token']").value).toBe("test-csrf-token")
    expect(document.querySelector(".m3-location-dialog")).toBeNull()
  })

  it("marks the button busy while the browser prompt is open", () => {
    setGeolocation({ getCurrentPosition: () => {} })

    button.click()

    expect(button.disabled).toBe(true)
    expect(button.getAttribute("aria-busy")).toBe("true")
  })

  it("shows the denied dialog with manual entry but no Settings choice", () => {
    setGeolocation({
      getCurrentPosition: (_success, error) => error({ code: 1 }),
    })

    button.click()

    expect(submitSpy).not.toHaveBeenCalled()
    expect(button.disabled).toBe(false)
    const dialog = document.querySelector(".m3-location-dialog")
    expect(dialog).not.toBeNull()
    expect(dialog.textContent).toContain("can't access your location")
    expect(dialog.querySelector("[data-role='manual']")).not.toBeNull()
    expect(dialog.querySelector("[data-role='settings']")).toBeNull()
    expect(dialog.querySelector("[data-role='cancel']")).not.toBeNull()
  })

  it("shows the unavailable copy when the browser can't get a fix", () => {
    setGeolocation({
      getCurrentPosition: (_success, error) => error({ code: 2 }),
    })

    button.click()

    expect(submitSpy).not.toHaveBeenCalled()
    expect(document.querySelector(".m3-location-dialog").textContent).toContain("Couldn't get your location")
  })

  it("offers the dialog even when the browser has no geolocation at all", () => {
    setGeolocation(undefined)

    button.click()

    expect(document.querySelector(".m3-location-dialog")).not.toBeNull()
    expect(button.disabled).toBe(false)
  })

  it("navigates to the New Spot form when the angler chooses manual entry", () => {
    setGeolocation({
      getCurrentPosition: (_success, error) => error({ code: 1 }),
    })
    button.click()

    document.querySelector("[data-role='manual']").click()

    expect(assignSpy).toHaveBeenCalledWith("/spots/new")
  })

  it("stands down when the native bridge advertises the geolocation component", () => {
    const getCurrentPosition = vi.fn()
    setGeolocation({ getCurrentPosition })
    Object.defineProperty(navigator, "userAgent", {
      value: "Spot2Fish iOS/1.0; Turbo Native iOS; bridge-components: [geolocation map-picker]",
      configurable: true,
    })

    button.click()

    expect(getCurrentPosition).not.toHaveBeenCalled()
    expect(submitSpy).not.toHaveBeenCalled()
    expect(document.querySelector(".m3-location-dialog")).toBeNull()
  })
})

describe("geolocation_controller without a button target", () => {
  let assignSpy, submitSpy

  const mountBare = (action) =>
    mount(
      "geolocation",
      GeolocationController,
      `<div data-controller="geolocation" data-geolocation-url-value="/discover?type=public_spots">
         <a href="/discover" id="trigger" data-action="click->geolocation#${action}">Near me</a>
       </div>`
    )

  beforeEach(() => {
    Object.defineProperty(navigator, "userAgent", { value: "Mozilla/5.0 (jsdom)", configurable: true })
    assignSpy = vi.fn()
    vi.stubGlobal("location", { origin: "http://localhost", assign: assignSpy })
    submitSpy = vi.spyOn(HTMLFormElement.prototype, "requestSubmit").mockImplementation(() => {})
  })

  afterEach(() => {
    document.querySelectorAll("form[action$='/spots/quick']").forEach((n) => n.remove())
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    teardown()
  })

  it("locate still redirects with the fix, keeps existing query params, and cancels the link's own navigation", async () => {
    setGeolocation({
      getCurrentPosition: (success) => success({ coords: { latitude: 29.76, longitude: -95.36 } }),
    })
    await mountBare("locate")
    const click = new MouseEvent("click", { bubbles: true, cancelable: true })

    document.getElementById("trigger").dispatchEvent(click)

    expect(click.defaultPrevented).toBe(true)
    const url = new URL(assignSpy.mock.calls[0][0])
    expect(url.pathname).toBe("/discover")
    expect(url.searchParams.get("type")).toBe("public_spots")
    expect(url.searchParams.get("lat")).toBe("29.76")
    expect(url.searchParams.get("lng")).toBe("-95.36")
  })

  it("mark still POSTs the fix to the default quick-create URL", async () => {
    setGeolocation({
      getCurrentPosition: (success) => success({ coords: { latitude: 28.1, longitude: -80.6 } }),
    })
    await mountBare("mark")

    document.getElementById("trigger").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

    expect(submitSpy).toHaveBeenCalledTimes(1)
    const form = document.querySelector("form[action$='/spots/quick']")
    expect(form.querySelector("input[name='lat']").value).toBe("28.1")
    expect(form.querySelector("input[name='long']").value).toBe("-80.6")
  })
})

describe("geolocation_controller #locate busy state", () => {
  let element, button

  beforeEach(async () => {
    Object.defineProperty(navigator, "userAgent", { value: "Mozilla/5.0 (jsdom)", configurable: true })
    vi.stubGlobal("location", { origin: "http://localhost", assign: vi.fn() })
    ;({ element } = await mount("geolocation", GeolocationController, HTML))
    button = element.querySelector("[data-geolocation-target='button']")
  })

  afterEach(() => {
    vi.unstubAllGlobals()
    teardown()
  })

  it("disables the button while the browser permission prompt is open", () => {
    setGeolocation({ getCurrentPosition: () => {} })

    button.click()

    expect(button.disabled).toBe(true)
    expect(button.getAttribute("aria-busy")).toBe("true")
  })

  it("clears aria-busy again once permission is denied", () => {
    setGeolocation({ getCurrentPosition: (_success, error) => error({ code: 1 }) })

    button.click()

    expect(button.disabled).toBe(false)
    expect(button.getAttribute("aria-busy")).toBe("false")
  })
})
