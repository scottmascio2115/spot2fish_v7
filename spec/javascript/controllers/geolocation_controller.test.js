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
