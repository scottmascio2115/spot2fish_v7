import { describe, it, expect, vi } from "vitest"

// Stub the bridge package: BridgeComponent.shouldLoad checks the native app's
// user agent, which jsdom does not carry. A plain Controller always loads, so
// the bridge controllers register like any other.
vi.mock("@hotwired/hotwire-native-bridge", async () => {
  const { Controller } = await import("@hotwired/stimulus")
  return {
    BridgeComponent: class extends Controller {
      static component = ""
      send() {}
    },
  }
})

// Leaflet touches real DOM geometry on import of its plugins; the manifest test
// only needs the controller classes, not a working map.
vi.mock("leaflet", () => ({ default: {} }))
vi.mock("leaflet.markercluster", () => ({}))

// Every controller file on disk, keyed by path. Vite resolves this at transform
// time, so a controller added to the directory shows up here automatically.
const controllerFiles = import.meta.glob("../../../app/javascript/controllers/**/*_controller.js", {
  eager: true,
})

// Stimulus naming convention used by `bin/rails stimulus:manifest:update`:
// controllers/bridge/map_picker_controller.js -> "bridge--map-picker".
const identifierFor = (path) =>
  path
    .replace(/^.*\/app\/javascript\/controllers\//, "")
    .replace(/_controller\.js$/, "")
    .replace(/\//g, "--")
    .replace(/_/g, "-")

const { application } = await import("../../../app/javascript/controllers/application.js")
await import("../../../app/javascript/controllers/index.js")

const registered = () =>
  Object.fromEntries(
    application.router.modules.map((module) => [module.identifier, module.definition.controllerConstructor])
  )

describe("controllers/index.js (Stimulus manifest)", () => {
  it("finds the controller files (guards the glob itself)", () => {
    const identifiers = Object.keys(controllerFiles).map(identifierFor)

    expect(identifiers.length).toBeGreaterThanOrEqual(20)
    expect(identifiers).toContain("combobox")
    expect(identifiers).toContain("bridge--map-picker")
    expect(identifiers).toContain("us-map")
  })

  it("registers every controller file under its conventional identifier, and nothing else", () => {
    const expected = Object.keys(controllerFiles).map(identifierFor).sort()

    expect(Object.keys(registered()).sort()).toEqual(expected)
  })

  it("registers each identifier with the class its own file exports", () => {
    const byIdentifier = registered()

    // Stimulus registers a "blessed" subclass (adds target/value accessors),
    // so compare through the prototype chain rather than by identity.
    for (const [path, module] of Object.entries(controllerFiles)) {
      const constructor = byIdentifier[identifierFor(path)]
      expect(Object.getPrototypeOf(constructor), path).toBe(module.default)
    }
  })

  it("starts one shared application, quiet by default, and exposes it for debugging", () => {
    expect(window.Stimulus).toBe(application)
    expect(application.debug).toBe(false)
  })

  it("connects a registered controller to matching markup", async () => {
    document.body.innerHTML = `
      <div data-controller="composer">
        <button data-composer-target="trigger">New post</button>
        <div data-composer-target="form"></div>
      </div>`
    await Promise.resolve()
    await Promise.resolve()

    // composer#connect collapses the form; proves the manifest wiring is live.
    expect(document.querySelector("[data-composer-target='form']").hidden).toBe(true)
    document.body.innerHTML = ""
  })
})
