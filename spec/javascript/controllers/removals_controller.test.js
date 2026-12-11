import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import RemovalsController from "../../../app/javascript/controllers/removals_controller.js"
import { mount, teardown, flush } from "../test_helper.js"

const HTML = `<div data-controller="removals" class="flash">Saved!</div>`
const LONG_MESSAGE = "x".repeat(120) // 120 chars * 60ms = 7200ms
const LONG_HTML = `<div data-controller="removals" class="m3-snackbar--error">${LONG_MESSAGE}</div>`

// jsdom reports readyState "complete" and visibilityState "visible" by default;
// override them per test to simulate a page that is still loading or hidden.
function setDocumentState(name, value) {
  Object.defineProperty(document, name, { configurable: true, get: () => value })
}

function resetDocumentState() {
  delete document.readyState
  delete document.visibilityState
}

describe("removals_controller", () => {
  beforeEach(() => {
    vi.useFakeTimers()
  })

  afterEach(() => {
    vi.useRealTimers()
    teardown()
    resetDocumentState()
  })

  describe("on an already-loaded, visible page (Turbo visit / stream insert)", () => {
    it("fades out after the delay, then removes itself on transitionend", async () => {
      const { element } = await mount("removals", RemovalsController, HTML)
      expect(element.classList.contains("fade")).toBe(false)

      vi.advanceTimersByTime(5000)
      expect(element.classList.contains("fade")).toBe(true)
      expect(element.isConnected).toBe(true)

      element.dispatchEvent(new Event("transitionend"))
      expect(element.isConnected).toBe(false)
    })

    it("does not fade before the minimum delay elapses", async () => {
      const { element } = await mount("removals", RemovalsController, HTML)

      vi.advanceTimersByTime(4999)
      expect(element.classList.contains("fade")).toBe(false)
      expect(element.isConnected).toBe(true)
    })

    it("keeps longer messages up longer, capped at ten seconds", async () => {
      let { element } = await mount("removals", RemovalsController, LONG_HTML)

      vi.advanceTimersByTime(7199)
      expect(element.classList.contains("fade")).toBe(false)
      vi.advanceTimersByTime(1)
      expect(element.classList.contains("fade")).toBe(true)

      const huge = `<div data-controller="removals">${"x".repeat(1000)}</div>`
      ;({ element } = await mount("removals", RemovalsController, huge))
      vi.advanceTimersByTime(9999)
      expect(element.classList.contains("fade")).toBe(false)
      vi.advanceTimersByTime(1)
      expect(element.classList.contains("fade")).toBe(true)
    })
  })

  describe("while the page is still loading", () => {
    it("does not start the countdown until load fires", async () => {
      setDocumentState("readyState", "interactive")
      const { element } = await mount("removals", RemovalsController, HTML)

      vi.advanceTimersByTime(60000)
      expect(element.classList.contains("fade")).toBe(false)

      setDocumentState("readyState", "complete")
      window.dispatchEvent(new Event("load"))

      vi.advanceTimersByTime(4999)
      expect(element.classList.contains("fade")).toBe(false)
      vi.advanceTimersByTime(1)
      expect(element.classList.contains("fade")).toBe(true)
    })
  })

  describe("in a hidden tab", () => {
    it("waits for the tab to become visible", async () => {
      setDocumentState("visibilityState", "hidden")
      const { element } = await mount("removals", RemovalsController, HTML)

      vi.advanceTimersByTime(60000)
      expect(element.classList.contains("fade")).toBe(false)

      setDocumentState("visibilityState", "visible")
      document.dispatchEvent(new Event("visibilitychange"))

      vi.advanceTimersByTime(4999)
      expect(element.classList.contains("fade")).toBe(false)
      vi.advanceTimersByTime(1)
      expect(element.classList.contains("fade")).toBe(true)
    })

    it("restarts the countdown when the tab is hidden part-way through", async () => {
      const { element } = await mount("removals", RemovalsController, HTML)
      vi.advanceTimersByTime(4000)

      setDocumentState("visibilityState", "hidden")
      document.dispatchEvent(new Event("visibilitychange"))
      vi.advanceTimersByTime(60000)
      expect(element.classList.contains("fade")).toBe(false)

      setDocumentState("visibilityState", "visible")
      document.dispatchEvent(new Event("visibilitychange"))
      vi.advanceTimersByTime(4999)
      expect(element.classList.contains("fade")).toBe(false)
      vi.advanceTimersByTime(1)
      expect(element.classList.contains("fade")).toBe(true)
    })

    it("still waits for visibility after load fires in the background", async () => {
      setDocumentState("readyState", "interactive")
      setDocumentState("visibilityState", "hidden")
      const { element } = await mount("removals", RemovalsController, HTML)

      setDocumentState("readyState", "complete")
      window.dispatchEvent(new Event("load"))
      vi.advanceTimersByTime(60000)
      expect(element.classList.contains("fade")).toBe(false)

      setDocumentState("visibilityState", "visible")
      document.dispatchEvent(new Event("visibilitychange"))
      vi.advanceTimersByTime(5000)
      expect(element.classList.contains("fade")).toBe(true)
    })
  })

  describe("disconnect", () => {
    it("clears the pending countdown", async () => {
      const { element } = await mount("removals", RemovalsController, HTML)
      vi.advanceTimersByTime(1000)
      expect(vi.getTimerCount()).toBe(1)

      element.remove()
      await flush()
      expect(vi.getTimerCount()).toBe(0)

      vi.advanceTimersByTime(60000)
      expect(element.classList.contains("fade")).toBe(false)
    })

    it("stops listening for load and visibility changes", async () => {
      setDocumentState("readyState", "interactive")
      const { element } = await mount("removals", RemovalsController, HTML)
      element.remove()
      await flush()

      setDocumentState("readyState", "complete")
      window.dispatchEvent(new Event("load"))
      document.dispatchEvent(new Event("visibilitychange"))

      expect(vi.getTimerCount()).toBe(0)
      vi.advanceTimersByTime(60000)
      expect(element.classList.contains("fade")).toBe(false)
    })
  })
})
