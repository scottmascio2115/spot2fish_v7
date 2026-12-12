import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import { mount, teardown, flush } from "../test_helper.js"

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

  describe("where the browser can tell what is on screen", () => {
    let observers

    beforeEach(() => {
      observers = []
      vi.stubGlobal("IntersectionObserver", class {
        constructor(callback, options) {
          Object.assign(this, { callback, options, observe: vi.fn(), disconnect: vi.fn() })
          observers.push(this)
        }
      })
    })

    it("draws nothing (and fetches no tiles) until the card nears the viewport", async () => {
      const { element } = await mount("map", MapController, html('data-map-lat-value="27.95" data-map-lng-value="-82.46"'))

      expect(L.map).not.toHaveBeenCalled()
      expect(L.tileLayer).not.toHaveBeenCalled()
      expect(observers[0].observe).toHaveBeenCalledWith(element)

      observers[0].callback([{ isIntersecting: false }])
      expect(L.map).not.toHaveBeenCalled()

      observers[0].callback([{ isIntersecting: true }])
      expect(L.map).toHaveBeenCalledTimes(1)
      expect(L.tileLayer).toHaveBeenCalledTimes(1)
      expect(observers[0].disconnect).toHaveBeenCalled()
    })

    it("stops watching when the card leaves the page before it was drawn", async () => {
      const { app, element } = await mount("map", MapController, html('data-map-lat-value="10" data-map-lng-value="20"'))

      app.getControllerForElementAndIdentifier(element, "map").disconnect()

      expect(observers[0].disconnect).toHaveBeenCalled()
      expect(mapInstance.remove).not.toHaveBeenCalled()
    })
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

describe("map_controller coordinate guards and options", () => {
  beforeEach(() => {
    vi.stubGlobal("requestAnimationFrame", (cb) => cb())
  })

  afterEach(() => {
    vi.clearAllMocks()
    vi.unstubAllGlobals()
    teardown()
  })

  it("does not plot a pin at 0,0 when only one coordinate is present", async () => {
    await mount("map", MapController, html('data-map-lat-value="27.95"'))
    expect(L.map).not.toHaveBeenCalled()

    await mount("map", MapController, html('data-map-lng-value="-82.46"'))
    expect(L.map).not.toHaveBeenCalled()
    expect(L.circleMarker).not.toHaveBeenCalled()
  })

  it("does not turn a blank coordinate into 0", async () => {
    await mount("map", MapController, html('data-map-lat-value="27.95" data-map-lng-value=""'))
    expect(L.map).not.toHaveBeenCalled()

    await mount("map", MapController, html('data-map-lat-value="" data-map-lng-value="-82.46"'))
    expect(L.map).not.toHaveBeenCalled()

    await mount("map", MapController, html('data-map-lat-value="27.95" data-map-lng-value="   "'))
    expect(L.map).not.toHaveBeenCalled()
    expect(L.circleMarker).not.toHaveBeenCalled()
  })

  it("does not build a map from non-numeric coordinates", async () => {
    await mount("map", MapController, html('data-map-lat-value="abc" data-map-lng-value="-82.46"'))
    expect(L.map).not.toHaveBeenCalled()

    await mount("map", MapController, html('data-map-lat-value="27.95" data-map-lng-value="Infinity"'))
    expect(L.map).not.toHaveBeenCalled()
    expect(L.tileLayer).not.toHaveBeenCalled()
  })

  it("plots a real 0,0 coordinate when both values are given explicitly", async () => {
    await mount("map", MapController, html('data-map-lat-value="0" data-map-lng-value="0"'))

    expect(L.circleMarker).toHaveBeenCalledWith([0, 0], expect.any(Object))
  })

  it("defaults to zoom 12, honours an explicit zoom, and stays non-interactive", async () => {
    await mount("map", MapController, html('data-map-lat-value="10" data-map-lng-value="20"'))
    expect(L.map.mock.calls[0][1].zoom).toBe(12)

    await mount("map", MapController, html('data-map-lat-value="10" data-map-lng-value="20" data-map-zoom-value="9"'))
    const options = L.map.mock.calls[1][1]
    expect(options.zoom).toBe(9)
    expect(options).toMatchObject({ dragging: false, zoomControl: false, doubleClickZoom: false, keyboard: false })
  })

  it("has no map to tear down when it never initialized", async () => {
    const { element, controller } = await mount("map", MapController, html(""))

    element.remove()
    await flush()

    expect(mapInstance.remove).not.toHaveBeenCalled()
    expect(controller.map).toBeUndefined()
  })

  it("removes the Leaflet map exactly once when its element leaves the page", async () => {
    const { element, controller } = await mount(
      "map",
      MapController,
      html('data-map-lat-value="10" data-map-lng-value="20"')
    )

    element.remove()
    await flush()
    controller.disconnect() // a second disconnect must not double-remove

    expect(mapInstance.remove).toHaveBeenCalledTimes(1)
    expect(controller.map).toBeNull()
  })
})
