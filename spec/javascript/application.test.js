import { describe, it, expect, beforeAll, beforeEach, afterEach, vi } from "vitest"

// The app entry point, loaded for real: Turbo, the Stimulus manifest, the
// Material registrations all import cleanly under jsdom. Only
// the Google Maps API (a remote script in production) is faked, per test.
//
// Importing it installs document/window listeners once for this file, so every
// test drives them the way the browser would: by dispatching the event.

// jsdom has no layout engine; Turbo's <turbo-frame> only needs the constructor.
if (!globalThis.IntersectionObserver) {
  globalThis.IntersectionObserver = class {
    observe() {}
    unobserve() {}
    disconnect() {}
  }
}

let application

beforeAll(async () => {
  // Lit (under @material/web) prints a one-time "dev mode" notice on import;
  // mark it as already issued so the run stays quiet.
  ;(globalThis.litIssuedWarnings ??= new Set()).add("dev-mode")
  await import("../../app/javascript/application.js")
  ;({ application } = await import("../../app/javascript/controllers/application.js"))
  // The whole bundle (Turbo, Material) is transformed here; allow for
  // a loaded CI machine running every test file in parallel with coverage on.
}, 60_000)

// Turbo's own listeners (turbo-rails reads detail.fetchOptions on every
// turbo:before-fetch-request) run too, so events carry a realistic detail.
const DETAILS = {
  "turbo:before-fetch-request": () => ({ fetchOptions: { method: "GET", headers: {} }, url: new URL("http://localhost:3000/feed") }),
}
const fire = (type, target = document) =>
  target.dispatchEvent(new CustomEvent(type, { bubbles: true, detail: DETAILS[type]?.() ?? {} }))

// A listener that throws does not make dispatchEvent throw: jsdom reports it
// on window instead. Collect those so "does not blow up" is a real assertion.
let uncaught
const recordUncaught = (event) => {
  event.preventDefault()
  uncaught.push(event.message)
}

beforeEach(() => {
  uncaught = []
  window.addEventListener("error", recordUncaught)
  document.body.innerHTML = ""
})

afterEach(() => {
  window.removeEventListener("error", recordUncaught)
  vi.useRealTimers()
  vi.unstubAllGlobals()
  vi.restoreAllMocks()
  document.body.innerHTML = ""
})

describe("application.js registrations", () => {
  it("registers the nested-form package controller on the same application as the manifest", () => {
    const identifiers = application.router.modules.map((module) => module.identifier)

    expect(identifiers).toContain("nested-form")
    expect(identifiers).toContain("combobox") // a manifest controller, same instance
    expect(window.Stimulus).toBe(application)
  })

  it("leaves the chart libraries to the admin bundle", () => {
    expect(window.Chartkick).toBeUndefined()
  })

  it("exposes initMap for the Google Maps async loader callback", () => {
    expect(typeof window.initMap).toBe("function")
  })
})

describe("application.js page spinner", () => {
  const spinner = () => document.getElementById("spinner")

  beforeEach(() => {
    document.body.innerHTML = '<div id="spinner"></div>'
  })

  it("shows when a Turbo fetch starts and hides when its response arrives", () => {
    fire("turbo:before-fetch-request")
    expect(spinner().classList.contains("show")).toBe(true)

    fire("turbo:before-fetch-response")
    expect(spinner().classList.contains("show")).toBe(false)
  })

  it("does not show on a bare link click (a native modal may swallow the fetch)", () => {
    fire("turbo:click")

    expect(spinner().classList.contains("show")).toBe(false)
  })

  it("hides on turbo:load", () => {
    fire("turbo:before-fetch-request")

    fire("turbo:load")

    expect(spinner().classList.contains("show")).toBe(false)
  })

  it("hides when the page is shown again, e.g. returning from a native modal", () => {
    fire("turbo:before-fetch-request")
    expect(spinner().classList.contains("show")).toBe(true)

    window.dispatchEvent(new Event("pageshow"))

    expect(spinner().classList.contains("show")).toBe(false)
  })

  it("tolerates pages that render no spinner element", () => {
    document.body.innerHTML = "<main>no spinner here</main>"

    fire("turbo:before-fetch-request")
    fire("turbo:before-fetch-response")
    fire("turbo:load")
    window.dispatchEvent(new Event("pageshow"))

    expect(uncaught).toEqual([])
    expect(document.querySelector(".show")).toBeNull()
  })
})

describe("application.js turbo:frame-missing", () => {
  it("promotes a frame response without the frame to a full-page visit", () => {
    document.body.innerHTML = '<turbo-frame id="post_1"></turbo-frame>'
    const response = { url: "http://localhost:3000/users/sign_in" }
    const visit = vi.fn()
    const event = new CustomEvent("turbo:frame-missing", {
      bubbles: true,
      cancelable: true,
      detail: { response, visit },
    })

    document.getElementById("post_1").dispatchEvent(event)

    expect(visit).toHaveBeenCalledTimes(1)
    expect(visit).toHaveBeenCalledWith(response)
    expect(event.defaultPrevented).toBe(true) // suppresses Turbo's "Content missing"
  })
})

describe("application.js Material overlays", () => {
  it("closes open menus and dialogs before Turbo caches the page, leaving closed ones alone", () => {
    document.body.innerHTML = `
      <md-menu id="open-menu" open></md-menu>
      <md-menu id="closed-menu"></md-menu>
      <md-dialog id="open-dialog" open></md-dialog>
      <md-dialog id="closed-dialog"></md-dialog>`
    const close = {}
    for (const el of document.querySelectorAll("md-menu, md-dialog")) {
      close[el.id] = el.close = vi.fn()
    }

    fire("turbo:before-cache")

    expect(close["open-menu"]).toHaveBeenCalledTimes(1)
    expect(close["open-dialog"]).toHaveBeenCalledTimes(1)
    expect(close["closed-menu"]).not.toHaveBeenCalled()
    expect(close["closed-dialog"]).not.toHaveBeenCalled()
  })
})

// Fake of the slice of google.maps the New/Edit Spot form uses.
function stubGoogle() {
  const maps = []
  const markers = []
  const autocompletes = []

  class FakeMap {
    constructor(element, options) {
      this.element = element
      this.options = options
      this.listeners = {}
      this.panTo = vi.fn()
      this.setCenter = vi.fn()
      this.setZoom = vi.fn()
      maps.push(this)
    }

    addListener(name, callback) {
      this.listeners[name] = callback
    }
  }

  class FakeMarker {
    constructor(options) {
      this.options = options
      this.setMap = vi.fn()
      markers.push(this)
    }
  }

  class FakeAutocomplete {
    constructor(input) {
      this.input = input
      this.listeners = {}
      this.bindTo = vi.fn()
      autocompletes.push(this)
    }

    addListener(name, callback) {
      this.listeners[name] = callback
    }

    getPlace() {
      return this.place
    }

    choose(place) {
      this.place = place
      this.listeners.place_changed()
    }
  }

  vi.stubGlobal("google", {
    maps: {
      Map: FakeMap,
      Marker: FakeMarker,
      Animation: { DROP: "DROP" },
      places: { Autocomplete: FakeAutocomplete },
    },
  })
  return { maps, markers, autocompletes }
}

const latLng = (lat, lng) => ({ lat: () => lat, lng: () => lng })

const SPOT_FORM = `
  <div id="map"></div>
  <input id="pac-input">
  <input id="spot_lat">
  <input id="spot_long">
  <p id="spot-location-status">Using a default location</p>
`

const DEFAULT_CENTER = { lat: 26.709552148360842, lng: -82.26318349312675 }

describe("application.js spot form map (initMap)", () => {
  const lat = () => document.getElementById("spot_lat")
  const long = () => document.getElementById("spot_long")
  const status = () => document.getElementById("spot-location-status")

  it("does nothing when the Maps API has not loaded yet", () => {
    document.body.innerHTML = SPOT_FORM

    window.initMap()
    fire("turbo:load")
    fire("turbo:frame-load")

    expect(uncaught).toEqual([])
    expect(document.getElementById("map").dataset.mapInitialized).toBeUndefined()
    expect(lat().value).toBe("")
  })

  it("does nothing on pages without a #map container", () => {
    const { maps } = stubGoogle()
    document.body.innerHTML = '<input id="spot_lat"><input id="spot_long">'

    window.initMap()
    fire("turbo:load")

    expect(maps).toHaveLength(0)
    expect(lat().value).toBe("")
  })

  it("builds the map on the default center and seeds the coordinate fields without marking a pin as chosen", () => {
    const { maps, markers, autocompletes } = stubGoogle()
    document.body.innerHTML = SPOT_FORM

    window.initMap()

    expect(maps).toHaveLength(1)
    expect(maps[0].element).toBe(document.getElementById("map"))
    expect(maps[0].options).toEqual({ center: DEFAULT_CENTER, zoom: 10, mapTypeId: "hybrid" })
    expect(markers).toHaveLength(1)
    expect(markers[0].options).toEqual({ position: DEFAULT_CENTER, map: maps[0] })

    // These are the values the form would submit if the angler never clicks.
    expect(lat().value).toBe(String(DEFAULT_CENTER.lat))
    expect(long().value).toBe(String(DEFAULT_CENTER.lng))
    expect(lat().classList.contains("m3-pulse")).toBe(true)
    // ...so the "default location" warning must still be showing.
    expect(status().classList.contains("is-set")).toBe(false)

    expect(autocompletes).toHaveLength(1)
    expect(autocompletes[0].input).toBe(document.getElementById("pac-input"))
    expect(autocompletes[0].bindTo).toHaveBeenCalledWith("bounds", maps[0])
  })

  it("a map click moves the pin, writes the clicked coordinates, and flips the location hint", () => {
    const { maps, markers } = stubGoogle()
    document.body.innerHTML = SPOT_FORM
    window.initMap()
    const clicked = latLng(27.3364, -82.5307)

    maps[0].listeners.click({ latLng: clicked })

    expect(lat().value).toBe("27.3364")
    expect(long().value).toBe("-82.5307")
    expect(status().classList.contains("is-set")).toBe(true)
    expect(markers).toHaveLength(2)
    expect(markers[0].setMap).toHaveBeenCalledWith(null) // old pin removed
    expect(markers[1].options).toEqual({ animation: "DROP", position: clicked, map: maps[0] })
    expect(markers[1].setMap).not.toHaveBeenCalled()
    expect(maps[0].panTo).toHaveBeenCalledWith(clicked)
  })

  it("repeated clicks leave exactly one live pin and the last coordinates", () => {
    const { maps, markers } = stubGoogle()
    document.body.innerHTML = SPOT_FORM
    window.initMap()

    maps[0].listeners.click({ latLng: latLng(27, -82) })
    maps[0].listeners.click({ latLng: latLng(28.5, -81.25) })

    expect(markers).toHaveLength(3)
    expect(markers.filter((marker) => marker.setMap.mock.calls.length === 0)).toEqual([markers[2]])
    expect(lat().value).toBe("28.5")
    expect(long().value).toBe("-81.25")
    expect(lat().classList.contains("m3-pulse")).toBe(true)
  })

  it("choosing a searched place recenters, zooms in, and records its coordinates", () => {
    const { maps, markers, autocompletes } = stubGoogle()
    document.body.innerHTML = SPOT_FORM
    window.initMap()
    const location = latLng(30.3322, -81.6557)

    autocompletes[0].choose({ name: "Jacksonville", geometry: { location } })

    expect(maps[0].setCenter).toHaveBeenCalledWith(location)
    expect(maps[0].setZoom).toHaveBeenCalledWith(15)
    expect(markers[1].options.position).toBe(location)
    expect(lat().value).toBe("30.3322")
    expect(long().value).toBe("-81.6557")
    expect(status().classList.contains("is-set")).toBe(true)
  })

  it("free text with no matching place leaves the pin, the fields, and the hint untouched", () => {
    const log = vi.spyOn(console, "warn").mockImplementation(() => {})
    const { maps, markers, autocompletes } = stubGoogle()
    document.body.innerHTML = SPOT_FORM
    window.initMap()

    autocompletes[0].choose({ name: "asdf" })
    autocompletes[0].choose({ name: "asdf", geometry: {} })

    expect(maps[0].setCenter).not.toHaveBeenCalled()
    expect(markers).toHaveLength(1)
    expect(lat().value).toBe(String(DEFAULT_CENTER.lat))
    expect(status().classList.contains("is-set")).toBe(false)
    expect(log).toHaveBeenCalledWith("No details available for input: 'asdf'")
  })

  it("initializes a given #map only once however many load events fire", () => {
    const { maps } = stubGoogle()
    document.body.innerHTML = SPOT_FORM

    window.initMap() // Google's callback
    fire("turbo:load")
    fire("turbo:frame-load")
    window.initMap()

    expect(maps).toHaveLength(1)
    expect(document.getElementById("map").dataset.mapInitialized).toBe("true")
  })

  it("initializes from turbo:load alone when the API was already loaded by an earlier page", () => {
    const { maps } = stubGoogle()
    document.body.innerHTML = SPOT_FORM

    fire("turbo:load")

    expect(maps).toHaveLength(1)
    expect(lat().value).toBe(String(DEFAULT_CENTER.lat))
  })

  it("re-initializes for a fresh #map delivered by a later frame load", () => {
    const { maps } = stubGoogle()
    document.body.innerHTML = SPOT_FORM
    fire("turbo:frame-load")
    expect(maps).toHaveLength(1)

    document.body.innerHTML = SPOT_FORM // the new_spot frame rendered the form again
    fire("turbo:frame-load")

    expect(maps).toHaveLength(2)
    expect(maps[1].element).toBe(document.getElementById("map"))
  })

  it("still works as a map when the page has no coordinate fields or location hint", () => {
    const { maps, markers } = stubGoogle()
    document.body.innerHTML = '<div id="map"></div><input id="pac-input">'

    window.initMap()
    maps[0].listeners.click({ latLng: latLng(27, -82) })

    expect(uncaught).toEqual([])
    expect(markers).toHaveLength(2)
    expect(maps[0].panTo).toHaveBeenCalledTimes(1)
  })
})

describe("application.js Skipper chat auto-scroll", () => {
  const chatBody = () => {
    const body = document.querySelector(".chat-body")
    body.scroll = vi.fn()
    Object.defineProperty(body, "scrollHeight", { value: 480, configurable: true })
    return body
  }

  beforeEach(() => {
    vi.useFakeTimers()
  })

  it("scrolls the conversation to the bottom shortly after the page loads", () => {
    document.body.innerHTML = '<div class="chat-body"><p>Hi</p></div>'
    const body = chatBody()

    fire("turbo:load")
    expect(body.scroll).not.toHaveBeenCalled()

    vi.advanceTimersByTime(100)
    expect(body.scroll).toHaveBeenCalledTimes(1)
    expect(body.scroll).toHaveBeenCalledWith({ top: 480, behavior: "smooth" })
  })

  it("scrolls again when a new message is streamed into the conversation", async () => {
    document.body.innerHTML = '<div class="chat-body"><p>Hi</p></div>'
    const body = chatBody()
    fire("turbo:load")
    await vi.advanceTimersByTimeAsync(100)
    body.scroll.mockClear()

    const reply = document.createElement("p")
    reply.textContent = "Try a chartreuse jig."
    body.appendChild(reply)
    Object.defineProperty(body, "scrollHeight", { value: 960, configurable: true })
    await vi.advanceTimersByTimeAsync(100)

    expect(body.scroll).toHaveBeenCalledTimes(1)
    expect(body.scroll).toHaveBeenCalledWith({ top: 960, behavior: "smooth" })
  })

  it("ignores attribute-only changes inside the conversation", async () => {
    document.body.innerHTML = '<div class="chat-body"><p id="msg">Hi</p></div>'
    const body = chatBody()
    fire("turbo:load")
    await vi.advanceTimersByTimeAsync(100)
    body.scroll.mockClear()

    document.getElementById("msg").setAttribute("class", "is-read")
    await vi.advanceTimersByTimeAsync(500)

    expect(body.scroll).not.toHaveBeenCalled()
  })

  it("does nothing on pages without a chat, even if one appears later without a page load", async () => {
    document.body.innerHTML = "<main>feed</main>"

    fire("turbo:load")
    document.body.innerHTML = '<div class="chat-body"></div>'
    const body = chatBody()
    body.appendChild(document.createElement("p"))
    await vi.advanceTimersByTimeAsync(500)

    expect(uncaught).toEqual([])
    expect(body.scroll).not.toHaveBeenCalled()
  })
})

describe("the offline catch queue (S2F-201)", () => {
  afterEach(() => {
    localStorage.clear()
    document.head.innerHTML = ""
  })

  it("sends what waits on the phone from any signed-in page", async () => {
    document.head.innerHTML = '<meta name="angler-id" content="7">'
    localStorage.setItem("s2f:catch-queue:7:0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11", JSON.stringify({
      uuid: "0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11", fish_id: "1", spot_id: "3", bait: "", caught_at: "2026-06-01T06:00:00.000Z",
    }))
    const fetched = vi.fn(async (_url, { body }) => new Response(JSON.stringify(
      { client_uuid: JSON.parse(body).client_uuid, result: "saved" })))
    vi.stubGlobal("fetch", fetched)

    fire("turbo:load")

    await vi.waitFor(() => expect(localStorage.length).toBe(0))
    expect(fetched).toHaveBeenCalledTimes(1)
    expect(fetched.mock.calls[0][0]).toBe("/catches/bite")
  })
})
