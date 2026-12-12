import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import { mount, teardown } from "../test_helper.js"

// Stub the bridge package: BridgeComponent.shouldLoad checks the native app's
// user agent, and send() talks to the iOS shell — neither exists in jsdom.
vi.mock("@hotwired/hotwire-native-bridge", async () => {
  const { Controller } = await import("@hotwired/stimulus")
  return {
    BridgeComponent: class extends Controller {
      static component = ""
      send() {}
    },
  }
})

import BridgeGeolocationController from "../../../app/javascript/controllers/bridge/geolocation_controller.js"

const HTML = `
  <div data-controller="bridge--geolocation" data-bridge--geolocation-url-value="/discover">
    <button data-bridge--geolocation-target="button"
            data-action="click->bridge--geolocation#locate">Near me</button>
  </div>
`

describe("bridge/geolocation_controller", () => {
  let element, button, assignSpy, sendSpy

  beforeEach(async () => {
    assignSpy = vi.fn()
    vi.stubGlobal("location", { origin: "http://localhost", assign: assignSpy })
    sendSpy = vi.spyOn(BridgeGeolocationController.prototype, "send")
    ;({ element } = await mount("bridge--geolocation", BridgeGeolocationController, HTML))
    button = element.querySelector("button")
  })

  afterEach(() => {
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    teardown()
  })

  it("asks the native shell for a location and redirects with the reply", () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { latitude: 27.7, longitude: -82.6 } })
    )

    button.click()

    expect(sendSpy).toHaveBeenCalledWith("request", {}, expect.any(Function))
    const url = new URL(assignSpy.mock.calls[0][0])
    expect(url.pathname).toBe("/discover")
    expect(url.searchParams.get("lat")).toBe("27.7")
    expect(url.searchParams.get("lng")).toBe("-82.6")
  })

  it("re-enables the button and stays put when the shell reports no location", () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { latitude: null, longitude: null } })
    )

    button.click()

    expect(assignSpy).not.toHaveBeenCalled()
    expect(button.disabled).toBe(false)
  })

  it("marks the button busy while waiting on the shell", () => {
    sendSpy.mockImplementation(() => {})

    button.click()

    expect(button.disabled).toBe(true)
    expect(button.getAttribute("aria-busy")).toBe("true")
  })
})

// The spot form reuses this component to fill readonly lat/long fields (no redirect).
const FILL_HTML = `
  <div data-controller="bridge--geolocation">
    <input data-bridge--geolocation-target="lat" readonly>
    <input data-bridge--geolocation-target="long" readonly>
    <button data-bridge--geolocation-target="button"
            data-action="click->bridge--geolocation#fill">Use my location</button>
  </div>
`

describe("bridge/geolocation_controller #fill", () => {
  let element, button, latField, longField, sendSpy

  beforeEach(async () => {
    sendSpy = vi.spyOn(BridgeGeolocationController.prototype, "send")
    ;({ element } = await mount("bridge--geolocation", BridgeGeolocationController, FILL_HTML))
    button = element.querySelector("button")
    latField = element.querySelector("[data-bridge--geolocation-target='lat']")
    longField = element.querySelector("[data-bridge--geolocation-target='long']")
  })

  afterEach(() => {
    vi.restoreAllMocks()
    teardown()
  })

  it("writes the device location into both fields and stays on the page", () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { latitude: 30.2, longitude: -81.4 } })
    )
    const latChange = vi.fn(), longChange = vi.fn()
    latField.addEventListener("change", latChange)
    longField.addEventListener("change", longChange)

    button.click()

    expect(sendSpy).toHaveBeenCalledWith("request", {}, expect.any(Function))
    expect(latField.value).toBe("30.2")
    expect(longField.value).toBe("-81.4")
    expect(latChange).toHaveBeenCalled()
    expect(longChange).toHaveBeenCalled()
    expect(button.disabled).toBe(false)
  })

  it("re-enables the button and leaves fields untouched when no location is returned", () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { latitude: null, longitude: null } })
    )
    latField.value = "26.7"

    button.click()

    expect(latField.value).toBe("26.7")
    expect(button.disabled).toBe(false)
  })
})

// App-only "Mark Spot" one-tap create. Unlike locate/fill it POSTs to
// /spots/quick on a fix and shows an explicit two-choice error on failure.
const MARK_HTML = `
  <div data-controller="bridge--geolocation"
       data-bridge--geolocation-quick-url-value="/spots/quick"
       data-bridge--geolocation-new-spot-url-value="/spots/new">
    <button data-bridge--geolocation-target="button"
            data-action="click->bridge--geolocation#mark">Mark Spot</button>
  </div>
`

describe("bridge/geolocation_controller #mark", () => {
  let element, button, sendSpy, assignSpy, submitSpy, csrfMeta

  beforeEach(async () => {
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
    sendSpy = vi.spyOn(BridgeGeolocationController.prototype, "send")
    ;({ element } = await mount("bridge--geolocation", BridgeGeolocationController, MARK_HTML))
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

  it("POSTs the coordinates to /spots/quick when the shell returns a fix", () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { status: "ok", latitude: 28.1, longitude: -80.6 } })
    )

    button.click()

    expect(sendSpy).toHaveBeenCalledWith("request", {}, expect.any(Function))
    expect(submitSpy).toHaveBeenCalled()
    const form = document.querySelector("form[action$='/spots/quick']")
    expect(form).not.toBeNull()
    expect(form.method).toBe("post")
    expect(form.querySelector("input[name='lat']").value).toBe("28.1")
    expect(form.querySelector("input[name='long']").value).toBe("-80.6")
    expect(form.querySelector("input[name='authenticity_token']").value).toBe("test-csrf-token")
    // No error dialog on the happy path.
    expect(document.querySelector(".m3-location-dialog")).toBeNull()
  })

  it("keeps the button busy while awaiting the shell", () => {
    sendSpy.mockImplementation(() => {})

    button.click()

    expect(button.disabled).toBe(true)
    expect(button.getAttribute("aria-busy")).toBe("true")
  })

  it("does not POST, re-enables the button, and shows a denied error with both choices", () => {
    sendSpy.mockImplementation((event, data, callback) => {
      if (event === "request") callback({ data: { status: "denied", latitude: null, longitude: null } })
    })

    button.click()

    expect(submitSpy).not.toHaveBeenCalled()
    expect(button.disabled).toBe(false)
    const dialog = document.querySelector(".m3-location-dialog")
    expect(dialog).not.toBeNull()
    expect(dialog.textContent).toContain("can't access your location")
    expect(dialog.querySelector("[data-role='manual']")).not.toBeNull()
    expect(dialog.querySelector("[data-role='settings']")).not.toBeNull()
    expect(dialog.querySelector("[data-role='cancel']")).not.toBeNull()
  })

  it("shows the unavailable copy when the shell can't get a fix", () => {
    sendSpy.mockImplementation((event, data, callback) => {
      if (event === "request") callback({ data: { status: "unavailable" } })
    })

    button.click()

    expect(submitSpy).not.toHaveBeenCalled()
    const dialog = document.querySelector(".m3-location-dialog")
    expect(dialog.textContent).toContain("Location Services may be off")
  })

  it("navigates to the New Spot form when the angler chooses manual entry", () => {
    sendSpy.mockImplementation((event, data, callback) => {
      if (event === "request") callback({ data: { status: "denied" } })
    })
    button.click()

    document.querySelector("[data-role='manual']").click()

    expect(assignSpy).toHaveBeenCalledWith("/spots/new")
  })

  it("asks the shell to open Settings when that choice is picked", () => {
    sendSpy.mockImplementation((event, data, callback) => {
      if (event === "request") callback({ data: { status: "denied" } })
    })
    button.click()

    document.querySelector("[data-role='settings']").click()

    expect(sendSpy).toHaveBeenCalledWith("openSettings", {}, expect.any(Function))
  })
})

describe("bridge/geolocation_controller with partial markup or partial replies", () => {
  let assignSpy, submitSpy, sendSpy

  beforeEach(() => {
    assignSpy = vi.fn()
    vi.stubGlobal("location", { origin: "http://localhost", assign: assignSpy })
    submitSpy = vi.spyOn(HTMLFormElement.prototype, "requestSubmit").mockImplementation(() => {})
    HTMLDialogElement.prototype.showModal = vi.fn(function () {
      this.setAttribute("open", "")
    })
    HTMLDialogElement.prototype.close = vi.fn(function () {
      this.removeAttribute("open")
      this.dispatchEvent(new Event("close"))
    })
    sendSpy = vi.spyOn(BridgeGeolocationController.prototype, "send")
  })

  afterEach(() => {
    document
      .querySelectorAll(".m3-location-dialog, form[action$='/spots/quick']")
      .forEach((n) => n.remove())
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    teardown()
  })

  const reply = (data) => sendSpy.mockImplementation((event, _data, callback) => {
    if (event === "request") callback({ data })
  })

  it("fill re-enables the button and neither navigates nor posts when the form has no coordinate fields", async () => {
    reply({ latitude: 30.2, longitude: -81.4 })
    const { element } = await mount(
      "bridge--geolocation",
      BridgeGeolocationController,
      `<div data-controller="bridge--geolocation">
         <input data-bridge--geolocation-target="lat" readonly>
         <button data-bridge--geolocation-target="button"
                 data-action="click->bridge--geolocation#fill">Use my location</button>
       </div>`
    )
    const lat = element.querySelector("input")

    element.querySelector("button").click()

    // Half a coordinate pair is worse than none: latitude is left untouched.
    expect(lat.value).toBe("")
    expect(element.querySelector("button").disabled).toBe(false)
    expect(assignSpy).not.toHaveBeenCalled()
    expect(submitSpy).not.toHaveBeenCalled()
  })

  it("fill ignores a reply carrying only one coordinate", async () => {
    reply({ latitude: 30.2, longitude: null })
    const { element } = await mount("bridge--geolocation", BridgeGeolocationController, FILL_HTML)
    const lat = element.querySelector("[data-bridge--geolocation-target='lat']")
    const long = element.querySelector("[data-bridge--geolocation-target='long']")

    element.querySelector("button").click()

    expect(lat.value).toBe("")
    expect(long.value).toBe("")
  })

  it("locate redirects from a trigger that is not a button target", async () => {
    reply({ latitude: 27.7, longitude: -82.6 })
    const { element } = await mount(
      "bridge--geolocation",
      BridgeGeolocationController,
      `<div data-controller="bridge--geolocation" data-bridge--geolocation-url-value="/discover?type=public_spots">
         <a href="/discover" data-action="click->bridge--geolocation#locate">Near me</a>
       </div>`
    )
    const click = new MouseEvent("click", { bubbles: true, cancelable: true })

    element.querySelector("a").dispatchEvent(click)

    expect(click.defaultPrevented).toBe(true)
    const url = new URL(assignSpy.mock.calls[0][0])
    expect(url.searchParams.get("type")).toBe("public_spots")
    expect(url.searchParams.get("lat")).toBe("27.7")
    expect(url.searchParams.get("lng")).toBe("-82.6")
  })

  it("locate accepts a fix on the equator or prime meridian (0 is a coordinate, not 'missing')", async () => {
    reply({ latitude: 0, longitude: 0 })
    const { element } = await mount("bridge--geolocation", BridgeGeolocationController, HTML)

    element.querySelector("button").click()

    const url = new URL(assignSpy.mock.calls[0][0])
    expect(url.searchParams.get("lat")).toBe("0")
    expect(url.searchParams.get("lng")).toBe("0")
  })

  it("mark never posts a spot when the shell says ok but sends no coordinates", async () => {
    reply({ status: "ok", latitude: null, longitude: undefined })
    const { element } = await mount("bridge--geolocation", BridgeGeolocationController, MARK_HTML)

    element.querySelector("button").click()

    expect(submitSpy).not.toHaveBeenCalled()
    expect(document.querySelector("form[action$='/spots/quick']")).toBeNull()
    expect(document.querySelector(".m3-location-dialog").textContent).toContain("Location Services may be off")
    expect(element.querySelector("button").disabled).toBe(false)
  })

  it("mark never posts coordinates that arrive with a non-ok status", async () => {
    reply({ status: "denied", latitude: 28.1, longitude: -80.6 })
    const { element } = await mount("bridge--geolocation", BridgeGeolocationController, MARK_HTML)

    element.querySelector("button").click()

    expect(submitSpy).not.toHaveBeenCalled()
    expect(document.querySelector(".m3-location-dialog").textContent).toContain("can't access your location")
  })
})
