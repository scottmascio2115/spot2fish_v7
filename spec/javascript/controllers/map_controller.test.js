import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import { mount, teardown } from "../test_helper.js"

// Leaflet touches real DOM geometry that jsdom can't provide, so mock it and
// assert the controller wires up the map/tiles/marker with the right inputs.
const mapInstance = {
  remove: vi.fn(),
  invalidateSize: vi.fn(),
}
const addTo = vi.fn(() => ({ addTo }))

vi.mock("leaflet", () => ({
  default: {
    map: vi.fn(() => mapInstance),
    tileLayer: vi.fn(() => ({ addTo })),
    circleMarker: vi.fn(() => ({ addTo })),
  },
}))

// Imported after vi.mock so the controller picks up the mocked module.
const L = (await import("leaflet")).default
const MapController = (await import("../../../app/javascript/controllers/map_controller.js")).default

const html = (attrs) => `<div data-controller="map" ${attrs}></div>`

describe("map_controller", () => {
  beforeEach(() => {
    vi.stubGlobal("requestAnimationFrame", (cb) => cb())
  })

  afterEach(() => {
    vi.clearAllMocks()
    vi.unstubAllGlobals()
    teardown()
  })

  it("initializes a map centered on the given coordinates", async () => {
    await mount("map", MapController, html('data-map-lat-value="27.95" data-map-lng-value="-82.46"'))

    expect(L.map).toHaveBeenCalledTimes(1)
    const options = L.map.mock.calls[0][1]
    expect(options.center).toEqual([27.95, -82.46])
    expect(options.scrollWheelZoom).toBe(false)
    expect(L.tileLayer).toHaveBeenCalledTimes(1)
    expect(L.circleMarker).toHaveBeenCalledWith([27.95, -82.46], expect.any(Object))
    expect(mapInstance.invalidateSize).toHaveBeenCalled()
  })

  it("does nothing when coordinates are missing", async () => {
    await mount("map", MapController, html(""))
    expect(L.map).not.toHaveBeenCalled()
  })

  it("tears down the map on disconnect", async () => {
    const { app, element } = await mount(
      "map",
      MapController,
      html('data-map-lat-value="10" data-map-lng-value="20"')
    )
    app.getControllerForElementAndIdentifier(element, "map").disconnect()
    expect(mapInstance.remove).toHaveBeenCalled()
  })
})
