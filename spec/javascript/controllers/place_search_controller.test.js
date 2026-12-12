import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import PlaceSearchController from "../../../app/javascript/controllers/place_search_controller.js"
import { mount, teardown, flush } from "../test_helper.js"

const HTML = `
  <form data-controller="place-search" data-place-search-url-value="/feed?type=public_spots">
    <input name="q"
           data-place-search-target="input"
           data-action="keydown->place-search#preventSubmit">
  </form>
`

// Minimal google.maps.places stub: captures the Autocomplete instance and lets
// tests fire place_changed with a canned place.
function stubGoogle() {
  const instances = []
  class FakeAutocomplete {
    constructor(input) {
      this.input = input
      this.listeners = {}
      instances.push(this)
    }

    addListener(event, callback) {
      this.listeners[event] = callback
    }

    firePlaceChanged(place) {
      this.place = place
      this.listeners.place_changed()
    }

    getPlace() {
      return this.place
    }
  }
  vi.stubGlobal("google", { maps: { places: { Autocomplete: FakeAutocomplete } } })
  return instances
}

describe("place_search_controller", () => {
  let assignSpy

  beforeEach(() => {
    assignSpy = vi.fn()
    // window.location.assign isn't configurable in jsdom, so stub the whole object.
    vi.stubGlobal("location", { origin: "http://localhost", assign: assignSpy })
  })

  afterEach(() => {
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    teardown()
  })

  it("attaches Places Autocomplete to the input on connect", async () => {
    const instances = stubGoogle()
    const { element } = await mount("place-search", PlaceSearchController, HTML)

    expect(instances).toHaveLength(1)
    expect(instances[0].input).toBe(element.querySelector("input"))
  })

  it("navigates with the selected place's coordinates and name", async () => {
    const instances = stubGoogle()
    await mount("place-search", PlaceSearchController, HTML)

    instances[0].firePlaceChanged({
      name: "Tampa",
      geometry: { location: { lat: () => 27.95, lng: () => -82.46 } },
    })

    expect(assignSpy).toHaveBeenCalledTimes(1)
    const url = new URL(assignSpy.mock.calls[0][0])
    expect(url.pathname).toBe("/feed")
    expect(url.searchParams.get("type")).toBe("public_spots")
    expect(url.searchParams.get("lat")).toBe("27.95")
    expect(url.searchParams.get("lng")).toBe("-82.46")
    expect(url.searchParams.get("q")).toBe("Tampa")
  })

  it("does not navigate when the place has no geometry (raw Enter falls back to form submit)", async () => {
    const instances = stubGoogle()
    await mount("place-search", PlaceSearchController, HTML)

    instances[0].firePlaceChanged({ name: "half-typed text" })

    expect(assignSpy).not.toHaveBeenCalled()
  })

  it("retries until the Maps API loads, then gives up quietly if it never does", async () => {
    vi.useFakeTimers()
    const { controller } = await mount("place-search", PlaceSearchController, HTML)

    // No google yet: keeps polling without attaching or throwing.
    expect(controller.autocomplete).toBeUndefined()

    const instances = stubGoogle()
    await vi.advanceTimersByTimeAsync(250)

    expect(instances).toHaveLength(1)
    vi.useRealTimers()
  })

  it("blocks Enter from submitting the form while the suggestion dropdown is open", async () => {
    stubGoogle()
    const { element } = await mount("place-search", PlaceSearchController, HTML)
    const input = element.querySelector("input")

    const dropdown = document.createElement("div")
    dropdown.className = "pac-container"
    document.body.appendChild(dropdown)
    // jsdom has no layout, so offsetParent is null by default — fake "visible".
    Object.defineProperty(dropdown, "offsetParent", { value: document.body })

    const event = new KeyboardEvent("keydown", { key: "Enter", cancelable: true, bubbles: true })
    input.dispatchEvent(event)
    expect(event.defaultPrevented).toBe(true)

    dropdown.remove()
    const plainEvent = new KeyboardEvent("keydown", { key: "Enter", cancelable: true, bubbles: true })
    input.dispatchEvent(plainEvent)
    expect(plainEvent.defaultPrevented).toBe(false)
  })
})

describe("place_search_controller polling limits and fallbacks", () => {
  let assignSpy, mounted

  const mountSearch = async () => {
    mounted = await mount("place-search", PlaceSearchController, HTML)
    return mounted
  }

  beforeEach(() => {
    assignSpy = vi.fn()
    vi.stubGlobal("location", { origin: "http://localhost", assign: assignSpy })
  })

  afterEach(async () => {
    // Detach so the controller disconnects and clears any pending poll.
    mounted?.element.remove()
    await flush()
    vi.useRealTimers()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    teardown()
  })

  it("stops polling for the Maps API after 20 attempts (5s) and never attaches late", async () => {
    vi.useFakeTimers()
    const { controller } = await mountSearch()

    await vi.advanceTimersByTimeAsync(19 * 250)
    expect(vi.getTimerCount()).toBe(1) // still waiting for the 20th retry

    await vi.advanceTimersByTimeAsync(250)
    expect(vi.getTimerCount()).toBe(0) // gave up

    const instances = stubGoogle()
    await vi.advanceTimersByTimeAsync(5000)
    expect(instances).toHaveLength(0)
    expect(controller.autocomplete).toBeUndefined()
  })

  it("cancels the pending poll when the form leaves the page before Maps loads", async () => {
    vi.useFakeTimers()
    const { element } = await mountSearch()
    expect(vi.getTimerCount()).toBe(1)

    element.remove()
    await flush()
    expect(vi.getTimerCount()).toBe(0)

    const instances = stubGoogle()
    await vi.advanceTimersByTimeAsync(1000)
    expect(instances).toHaveLength(0)
  })

  it("drops its Autocomplete reference on disconnect", async () => {
    stubGoogle()
    const { controller, element } = await mountSearch()
    expect(controller.autocomplete).not.toBeNull()

    element.remove()
    await flush()

    expect(controller.autocomplete).toBeNull()
  })

  it("navigates with coordinates only when the chosen place has no name", async () => {
    const instances = stubGoogle()
    await mountSearch()

    instances[0].firePlaceChanged({
      geometry: { location: { lat: () => 30.33, lng: () => -81.66 } },
    })

    const url = new URL(assignSpy.mock.calls[0][0])
    expect(url.searchParams.get("lat")).toBe("30.33")
    expect(url.searchParams.get("lng")).toBe("-81.66")
    expect(url.searchParams.has("q")).toBe(false)
    expect(url.searchParams.get("type")).toBe("public_spots") // existing query survives
  })

  it("does not navigate when Places reports nothing at all", async () => {
    const instances = stubGoogle()
    await mountSearch()

    instances[0].firePlaceChanged(undefined)
    instances[0].firePlaceChanged({ name: "Nowhere", geometry: {} })

    expect(assignSpy).not.toHaveBeenCalled()
  })

  it("only intercepts Enter, and only while the dropdown is actually visible", async () => {
    stubGoogle()
    const { element } = await mountSearch()
    const input = element.querySelector("input")
    const dropdown = document.createElement("div")
    dropdown.className = "pac-container"
    document.body.appendChild(dropdown)
    const keydown = (key) => {
      const event = new KeyboardEvent("keydown", { key, cancelable: true, bubbles: true })
      input.dispatchEvent(event)
      return event
    }

    // Present in the DOM but not laid out (Google hides it with display:none).
    expect(dropdown.offsetParent).toBeNull()
    expect(keydown("Enter").defaultPrevented).toBe(false)

    Object.defineProperty(dropdown, "offsetParent", { value: document.body })
    expect(keydown("ArrowDown").defaultPrevented).toBe(false)
    expect(keydown("a").defaultPrevented).toBe(false)
    expect(keydown("Enter").defaultPrevented).toBe(true)

    dropdown.remove()
  })
})
