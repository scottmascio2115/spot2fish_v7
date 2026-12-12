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

import BridgeMapPickerController from "../../../app/javascript/controllers/bridge/map_picker_controller.js"

const HTML = `
  <div data-controller="bridge--map-picker">
    <input data-bridge--map-picker-target="lat" value="26.7">
    <input data-bridge--map-picker-target="long" value="-82.2">
    <button data-action="click->bridge--map-picker#pick">Pick location on map</button>
  </div>
`

describe("bridge/map_picker_controller", () => {
  let element, button, latField, longField, sendSpy

  beforeEach(async () => {
    sendSpy = vi.spyOn(BridgeMapPickerController.prototype, "send")
    ;({ element } = await mount("bridge--map-picker", BridgeMapPickerController, HTML))
    button = element.querySelector("button")
    latField = element.querySelector("[data-bridge--map-picker-target='lat']")
    longField = element.querySelector("[data-bridge--map-picker-target='long']")
  })

  afterEach(() => {
    vi.restoreAllMocks()
    teardown()
  })

  it("sends the current coordinates so the native map opens centered on them", () => {
    sendSpy.mockImplementation(() => {})

    button.click()

    expect(sendSpy).toHaveBeenCalledWith(
      "pick",
      { latitude: 26.7, longitude: -82.2 },
      expect.any(Function)
    )
  })

  it("writes the picked coordinates back into the form fields", () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { latitude: 28.1, longitude: -80.9 } })
    )
    // Both fields must fire input+change so any listeners (and the submitted
    // value) reflect the new coordinates, not just latitude.
    const latChange = vi.fn(), longChange = vi.fn(), latInput = vi.fn()
    latField.addEventListener("change", latChange)
    longField.addEventListener("change", longChange)
    latField.addEventListener("input", latInput)

    button.click()

    expect(latField.value).toBe("28.1")
    expect(longField.value).toBe("-80.9")
    expect(latChange).toHaveBeenCalled()
    expect(longChange).toHaveBeenCalled()
    expect(latInput).toHaveBeenCalled()
  })

  it("leaves the fields alone when the picker is cancelled", () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { latitude: null, longitude: null } })
    )

    button.click()

    expect(latField.value).toBe("26.7")
    expect(longField.value).toBe("-82.2")
  })
})

describe("bridge/map_picker_controller with blank or partial coordinates", () => {
  let element, button, latField, longField, sendSpy

  beforeEach(async () => {
    sendSpy = vi.spyOn(BridgeMapPickerController.prototype, "send")
    ;({ element } = await mount("bridge--map-picker", BridgeMapPickerController, HTML))
    button = element.querySelector("button")
    latField = element.querySelector("[data-bridge--map-picker-target='lat']")
    longField = element.querySelector("[data-bridge--map-picker-target='long']")
  })

  afterEach(() => {
    vi.restoreAllMocks()
    teardown()
  })

  it("sends null coordinates for a new spot so the native map picks its own start", () => {
    sendSpy.mockImplementation(() => {})
    latField.value = ""
    longField.value = ""

    button.click()

    expect(sendSpy).toHaveBeenCalledWith("pick", { latitude: null, longitude: null }, expect.any(Function))
  })

  it("sends null, never NaN, for a field holding junk text", () => {
    sendSpy.mockImplementation(() => {})
    latField.value = "not a number"

    button.click()

    expect(sendSpy.mock.calls[0][1]).toEqual({ latitude: null, longitude: -82.2 })
  })

  it("sends a coordinate of 0 (equator, prime meridian) as 0, not as missing", () => {
    sendSpy.mockImplementation(() => {})
    latField.value = "0"
    longField.value = "0.0"

    button.click()

    expect(sendSpy.mock.calls[0][1]).toEqual({ latitude: 0, longitude: 0 })
  })

  it("cancels the button's default action so the form is not submitted", () => {
    sendSpy.mockImplementation(() => {})
    const click = new MouseEvent("click", { bubbles: true, cancelable: true })

    button.dispatchEvent(click)

    expect(click.defaultPrevented).toBe(true)
  })

  it("leaves both fields alone when the reply has only one coordinate", () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { latitude: 28.1 } })
    )

    button.click()

    expect(latField.value).toBe("26.7")
    expect(longField.value).toBe("-82.2")
  })
})
