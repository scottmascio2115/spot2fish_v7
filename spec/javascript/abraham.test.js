import { describe, it, expect, beforeEach, vi } from "vitest"

// Stub the heavy tour libraries — we only care about the runtime's own logic
// (globals, start guards, Turbo lifecycle), not Shepherd's rendering.
vi.mock("shepherd.js", () => ({ default: { activeTour: null } }))
vi.mock("js-cookie", () => ({ default: { get: vi.fn(), set: vi.fn() } }))

// Importing the module runs its side effects: it sets the globals and registers
// the document listeners once for this file.
import "../../app/javascript/abraham.js"

describe("abraham runtime", () => {
  beforeEach(() => {
    window.Abraham.tours = {}
    window.Abraham.incompleteTours = []
    window.Shepherd.activeTour = null
    document.body.innerHTML = ""
  })

  it("exposes the Shepherd, Cookies and Abraham globals the inline tour scripts need", () => {
    expect(window.Shepherd).toBeDefined()
    expect(window.Cookies).toBeDefined()
    expect(window.Abraham).toMatchObject({ tours: {}, incompleteTours: [] })
    expect(typeof window.Abraham.startTour).toBe("function")
    expect(typeof window.Abraham.startNextIncompleteTour).toBe("function")
  })

  describe("startTour", () => {
    it("starts the named tour when nothing else is running", () => {
      const start = vi.fn()
      window.Abraham.tours.demo = { start }

      window.Abraham.startTour("demo")

      expect(start).toHaveBeenCalledOnce()
    })

    it("does nothing while another tour is already active", () => {
      const start = vi.fn()
      window.Abraham.tours.demo = { start }
      window.Shepherd.activeTour = { id: "other" }

      window.Abraham.startTour("demo")

      expect(start).not.toHaveBeenCalled()
    })
  })

  describe("startNextIncompleteTour", () => {
    it("checks-and-starts the first incomplete tour", () => {
      const checkAndStart = vi.fn()
      window.Abraham.tours.first = { checkAndStart }
      window.Abraham.tours.second = { checkAndStart: vi.fn() }
      window.Abraham.incompleteTours = ["first", "second"]

      window.Abraham.startNextIncompleteTour()

      expect(checkAndStart).toHaveBeenCalledOnce()
      expect(window.Abraham.tours.second.checkAndStart).not.toHaveBeenCalled()
    })

    it("is a no-op when there are no incomplete tours", () => {
      expect(() => window.Abraham.startNextIncompleteTour()).not.toThrow()
    })

    it("does not start a tour while one is already active", () => {
      const checkAndStart = vi.fn()
      window.Abraham.tours.first = { checkAndStart }
      window.Abraham.incompleteTours = ["first"]
      window.Shepherd.activeTour = { id: "running" }

      window.Abraham.startNextIncompleteTour()

      expect(checkAndStart).not.toHaveBeenCalled()
    })
  })

  describe("Turbo lifecycle", () => {
    it("auto-starts the next tour on turbo:load", () => {
      const checkAndStart = vi.fn()
      window.Abraham.tours.first = { checkAndStart }
      window.Abraham.incompleteTours = ["first"]

      document.dispatchEvent(new Event("turbo:load"))

      expect(checkAndStart).toHaveBeenCalledOnce()
    })

    it("auto-starts the next tour on DOMContentLoaded", () => {
      const checkAndStart = vi.fn()
      window.Abraham.tours.first = { checkAndStart }
      window.Abraham.incompleteTours = ["first"]

      document.dispatchEvent(new Event("DOMContentLoaded"))

      expect(checkAndStart).toHaveBeenCalledOnce()
    })

    it("removes visible tours and resets state on turbo:before-cache", () => {
      document.body.innerHTML =
        `<div class="shepherd-element">a</div><div class="shepherd-element">b</div>`
      window.Abraham.tours.first = {}
      window.Abraham.incompleteTours = ["first"]

      document.dispatchEvent(new Event("turbo:before-cache"))

      expect(document.querySelectorAll(".shepherd-element")).toHaveLength(0)
      expect(window.Abraham.tours).toEqual({})
      expect(window.Abraham.incompleteTours).toEqual([])
    })

    it("removes the modal overlay and releases the active tour on turbo:before-cache", () => {
      // Shepherd renders the click-blocking overlay as a sibling of the step.
      document.body.innerHTML = `
        <div class="shepherd-element">step</div>
        <svg class="shepherd-modal-overlay-container shepherd-modal-is-visible"></svg>
        <main id="feed">feed</main>`
      const hide = vi.fn()
      window.Shepherd.activeTour = { hide }

      document.dispatchEvent(new Event("turbo:before-cache"))

      expect(document.querySelector(".shepherd-modal-overlay-container")).toBeNull()
      expect(document.getElementById("feed")).not.toBeNull()
      expect(hide).toHaveBeenCalledOnce()
      expect(window.Shepherd.activeTour).toBeNull()

      // The restored page registers its tour again and may start it.
      const checkAndStart = vi.fn()
      window.Abraham.tours.first = { checkAndStart }
      window.Abraham.incompleteTours = ["first"]
      document.dispatchEvent(new Event("turbo:load"))
      expect(checkAndStart).toHaveBeenCalledOnce()
    })

    it("releases an active tour that cannot be hidden, so the restored page can start again", () => {
      document.body.innerHTML = `<div class="shepherd-element">step</div>`
      window.Shepherd.activeTour = { id: "half-built" } // no hide()
      const checkAndStart = vi.fn()

      document.dispatchEvent(new Event("turbo:before-cache"))

      expect(window.Shepherd.activeTour).toBeNull()
      expect(document.querySelector(".shepherd-element")).toBeNull()

      window.Abraham.tours.first = { checkAndStart }
      window.Abraham.incompleteTours = ["first"]
      document.dispatchEvent(new Event("turbo:load"))
      expect(checkAndStart).toHaveBeenCalledOnce()
    })

    it("leaves the page untouched on turbo:before-cache when no tour is showing", () => {
      document.body.innerHTML = `<main id="feed">feed</main>`

      document.dispatchEvent(new Event("turbo:before-cache"))

      expect(document.getElementById("feed")).not.toBeNull()
      expect(window.Shepherd.activeTour).toBeNull()
    })
  })
})
