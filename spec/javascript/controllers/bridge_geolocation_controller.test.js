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
