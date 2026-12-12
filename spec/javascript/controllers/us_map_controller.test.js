import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import { mount, teardown } from "../test_helper.js"

// Leaflet touches real DOM geometry that jsdom can't provide, so mock it (and
// the markercluster plugin, which patches L) and assert the controller wires
// up the map, fetches the spot payload, and clusters the markers.
const mapInstance = {
  remove: vi.fn(),
  invalidateSize: vi.fn(),
  flyTo: vi.fn(),
}
const addTo = vi.fn(() => ({ addTo }))
const clusterGroup = {
  addLayer: vi.fn(),
  addTo: vi.fn(),
}
const markers = []

vi.mock("leaflet", () => ({
  default: {
    map: vi.fn(() => mapInstance),
    tileLayer: vi.fn(() => ({ addTo })),
    circleMarker: vi.fn(() => {
      const marker = { bindPopup: vi.fn(), on: vi.fn() }
      markers.push(marker)
      return marker
    }),
    markerClusterGroup: vi.fn(() => clusterGroup),
    Browser: { mobile: false },
  },
}))
vi.mock("leaflet.markercluster", () => ({}))

// Imported after vi.mock so the controller picks up the mocked module.
const L = (await import("leaflet")).default
const UsMapController = (await import("../../../app/javascript/controllers/us_map_controller.js")).default

const SPOTS = [
  { name: "Rocky Point", slug: "rocky-point", lat: 34.01, lng: -118.5, city: "Santa Monica", state: "California" },
  { name: "No Coords", slug: "no-coords", lat: null, lng: null, city: null, state: null },
  { name: "City Pier", slug: "city-pier", lat: 34.02, lng: -118.6, city: "Malibu", state: "California", verified: true },
]

const html = (attrs = "") =>
  `<div data-controller="us-map" data-us-map-url-value="/fishing-spots/map_data" ${attrs}></div>`

const mountMap = async (attrs) => {
  const mounted = await mount("us-map", UsMapController, html(attrs))
  // loadSpots resolves asynchronously after connect().
  await vi.waitFor(() => expect(clusterGroup.addTo).toHaveBeenCalled())
  return mounted
}

describe("us_map_controller", () => {
  beforeEach(() => {
    vi.stubGlobal("requestAnimationFrame", (cb) => cb())
    vi.stubGlobal(
      "fetch",
      vi.fn(() => Promise.resolve({ ok: true, json: () => Promise.resolve(SPOTS) }))
    )
  })

  afterEach(() => {
    vi.clearAllMocks()
    vi.unstubAllGlobals()
    markers.length = 0
    teardown()
  })

  it("initializes an interactive map framed on the continental US with capped zoom", async () => {
    await mountMap()

    expect(L.map).toHaveBeenCalledTimes(1)
    const options = L.map.mock.calls[0][1]
    expect(options.center).toEqual([39.8, -98.6])
    expect(options.zoom).toBe(4)
    expect(options.maxZoom).toBe(13) // fuzzed coords must never look GPS-precise
    expect(L.tileLayer.mock.calls[0][1].maxZoom).toBe(13)
  })

  it("fetches the spot payload and clusters only markers with valid coords", async () => {
    await mountMap()

    expect(fetch).toHaveBeenCalledWith("/fishing-spots/map_data", expect.any(Object))
    expect(L.markerClusterGroup).toHaveBeenCalledTimes(1)
    expect(L.circleMarker).toHaveBeenCalledTimes(2) // null-coord spot skipped
    expect(L.circleMarker).toHaveBeenCalledWith([34.01, -118.5], expect.any(Object))
    expect(clusterGroup.addLayer).toHaveBeenCalledTimes(2)
    expect(clusterGroup.addTo).toHaveBeenCalledWith(mapInstance)
  })

  it("flies to the spot when its marker is clicked", async () => {
    await mountMap()

    const clickHandler = markers[0].on.mock.calls.find(([event]) => event === "click")[1]
    clickHandler()
    expect(mapInstance.flyTo).toHaveBeenCalledWith([34.01, -118.5], 11)
  })

  it("builds a popup with name, location, and spot link — no coords for guests", async () => {
    await mountMap()

    const popup = markers[0].bindPopup.mock.calls[0][0]
    expect(popup.textContent).toContain("Rocky Point")
    expect(popup.textContent).toContain("Santa Monica, California")
    expect(popup.textContent).not.toContain("approx.")
    expect(popup.querySelector("a").getAttribute("href")).toBe("/fishing-spots/rocky-point")
  })

  it("shows approximate coords in the popup when showCoords is set", async () => {
    await mountMap('data-us-map-show-coords-value="true"')

    const popup = markers[0].bindPopup.mock.calls[0][0]
    expect(popup.textContent).toContain("approx. 34.01, -118.5")
  })

  it("shows exact coords without the approx. label for verified spots", async () => {
    await mountMap('data-us-map-show-coords-value="true"')

    const popup = markers[1].bindPopup.mock.calls[0][0]
    expect(popup.textContent).toContain("34.02, -118.6")
    expect(popup.textContent).not.toContain("approx. 34.02")
  })

  it("still renders the map when the fetch fails", async () => {
    fetch.mockImplementation(() => Promise.reject(new Error("network down")))
    await mount("us-map", UsMapController, html())

    expect(L.map).toHaveBeenCalledTimes(1)
    expect(L.markerClusterGroup).not.toHaveBeenCalled()
  })

  it("tears down the map on disconnect", async () => {
    const { app, element } = await mountMap()

    app.getControllerForElementAndIdentifier(element, "us-map").disconnect()
    expect(mapInstance.remove).toHaveBeenCalled()
  })

  it("teaser mode defers init until the element nears the viewport, then disables scroll trapping", async () => {
    let intersect
    const observerDisconnect = vi.fn()
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        constructor(callback) {
          intersect = callback
          this.disconnect = observerDisconnect
        }
        observe() {}
      }
    )

    await mount("us-map", UsMapController, html('data-us-map-teaser-value="true"'))
    expect(L.map).not.toHaveBeenCalled()

    intersect([{ isIntersecting: false }])
    expect(L.map).not.toHaveBeenCalled()

    intersect([{ isIntersecting: true }])
    await vi.waitFor(() => expect(clusterGroup.addTo).toHaveBeenCalled())
    expect(observerDisconnect).toHaveBeenCalled()
    const options = L.map.mock.calls[0][1]
    expect(options.scrollWheelZoom).toBe(false)
    expect(options.dragging).toBe(true) // desktop keeps panning; L.Browser.mobile disables it
  })

  it("teaser mode initializes eagerly when IntersectionObserver is unavailable", async () => {
    const original = window.IntersectionObserver
    delete window.IntersectionObserver
    try {
      await mountMap('data-us-map-teaser-value="true"')
      expect(L.map.mock.calls[0][1].scrollWheelZoom).toBe(false)
    } finally {
      if (original) window.IntersectionObserver = original
    }
  })

  it("teaser mode stops observing when disconnected before the map initializes", async () => {
    const observerDisconnect = vi.fn()
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        constructor() {
          this.disconnect = observerDisconnect
        }
        observe() {}
      }
    )

    const { app, element } = await mount("us-map", UsMapController, html('data-us-map-teaser-value="true"'))
    app.getControllerForElementAndIdentifier(element, "us-map").disconnect()
    expect(observerDisconnect).toHaveBeenCalled()
    expect(mapInstance.remove).not.toHaveBeenCalled()
  })
})

describe("us_map_controller degraded payloads and popup content", () => {
  const settle = () => new Promise((resolve) => setTimeout(resolve, 0))

  beforeEach(() => {
    vi.stubGlobal("requestAnimationFrame", (cb) => cb())
    vi.stubGlobal(
      "fetch",
      vi.fn(() => Promise.resolve({ ok: true, json: () => Promise.resolve(SPOTS) }))
    )
  })

  afterEach(() => {
    vi.clearAllMocks()
    vi.unstubAllGlobals()
    markers.length = 0
    L.Browser.mobile = false
    teardown()
  })

  it("renders the base map but requests nothing when no data URL is configured", async () => {
    await mount("us-map", UsMapController, '<div data-controller="us-map"></div>')
    await settle()

    expect(L.map).toHaveBeenCalledTimes(1)
    expect(fetch).not.toHaveBeenCalled()
    expect(L.markerClusterGroup).not.toHaveBeenCalled()
  })

  it("asks for JSON and adds no markers when the server answers with an error", async () => {
    const json = vi.fn(() => Promise.resolve([{ name: "Error page", lat: 1, lng: 2 }]))
    fetch.mockImplementation(() => Promise.resolve({ ok: false, status: 500, json }))

    await mount("us-map", UsMapController, html())
    await settle()

    expect(fetch).toHaveBeenCalledWith("/fishing-spots/map_data", { headers: { Accept: "application/json" } })
    expect(json).not.toHaveBeenCalled()
    expect(L.markerClusterGroup).not.toHaveBeenCalled()
    expect(L.circleMarker).not.toHaveBeenCalled()
  })

  it("drops the payload when the visitor navigated away before it arrived", async () => {
    let respond
    fetch.mockImplementation(() => new Promise((resolve) => { respond = resolve }))
    const { controller } = await mount("us-map", UsMapController, html())

    controller.disconnect()
    respond({ ok: true, json: () => Promise.resolve(SPOTS) })
    await settle()

    expect(mapInstance.remove).toHaveBeenCalledTimes(1)
    expect(L.markerClusterGroup).not.toHaveBeenCalled()
    expect(clusterGroup.addTo).not.toHaveBeenCalled()
  })

  it("skips spots whose coordinates are strings or NaN rather than plotting them", async () => {
    fetch.mockImplementation(() =>
      Promise.resolve({
        ok: true,
        json: () =>
          Promise.resolve([
            { name: "Stringy", slug: "stringy", lat: "34.01", lng: "-118.5" },
            { name: "Half", slug: "half", lat: 34.01, lng: NaN },
            { name: "Good", slug: "good", lat: 29.9, lng: -90.1 },
          ]),
      })
    )

    await mountMap()

    expect(L.circleMarker).toHaveBeenCalledTimes(1)
    expect(L.circleMarker).toHaveBeenCalledWith([29.9, -90.1], expect.any(Object))
  })

  it("popup omits the location line when the spot has no city or state", async () => {
    const { controller } = await mountMap()

    const popup = controller.popupHtml({ name: "Mystery Creek", slug: "mystery-creek", lat: 1, lng: 2 })

    expect(Array.from(popup.children).map((el) => el.tagName)).toEqual(["STRONG", "A"])
    expect(popup.textContent).toBe("Mystery CreekView spot")
  })

  it("popup shows a lone state or city without a dangling comma", async () => {
    const { controller } = await mountMap()

    const stateOnly = controller.popupHtml({ name: "A", slug: "a", city: null, state: "Florida" })
    const cityOnly = controller.popupHtml({ name: "B", slug: "b", city: "Destin", state: "" })

    expect(stateOnly.querySelector("div").textContent).toBe("Florida")
    expect(cityOnly.querySelector("div").textContent).toBe("Destin")
  })

  it("popup renders user-entered names as text, never as markup", async () => {
    const { controller } = await mountMap()

    const popup = controller.popupHtml({ name: '<img src=x onerror="alert(1)">', slug: "x", city: "<b>Hi</b>" })

    expect(popup.querySelector("img")).toBeNull()
    expect(popup.querySelector("b")).toBeNull()
    expect(popup.querySelector("strong").textContent).toBe('<img src=x onerror="alert(1)">')
  })

  it("teaser mode on a phone disables dragging so the map cannot trap page scroll", async () => {
    L.Browser.mobile = true
    const original = window.IntersectionObserver
    delete window.IntersectionObserver
    try {
      await mountMap('data-us-map-teaser-value="true"')
      const options = L.map.mock.calls[0][1]
      expect(options.dragging).toBe(false)
      expect(options.scrollWheelZoom).toBe(false)
    } finally {
      if (original) window.IntersectionObserver = original
    }
  })

  it("the full map leaves Leaflet's default drag and scroll-zoom behaviour alone", async () => {
    L.Browser.mobile = true
    await mountMap()

    const options = L.map.mock.calls[0][1]
    expect("dragging" in options).toBe(false)
    expect("scrollWheelZoom" in options).toBe(false)
  })
})
