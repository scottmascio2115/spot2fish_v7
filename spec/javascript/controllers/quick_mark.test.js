import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import { submitQuickMark, showLocationError } from "../../../app/javascript/controllers/quick_mark.js"

// quick_mark.js is the shared "Mark Spot" helper behind both geolocation
// controllers. Their own tests mock or only brush these functions, so this
// pins the helper itself: the exact form it posts (the coordinates are the
// angler's private spot) and every way out of the failure dialog.
describe("quick_mark", () => {
  afterEach(() => {
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    document.head.innerHTML = ""
    document.body.innerHTML = ""
  })

  describe("submitQuickMark", () => {
    let submitSpy

    beforeEach(() => {
      // jsdom does not implement form submission; capture the call instead.
      submitSpy = vi.spyOn(HTMLFormElement.prototype, "requestSubmit").mockImplementation(() => {})
    })

    function fields(form) {
      return Object.fromEntries(
        [...form.querySelectorAll("input")].map((input) => [input.name, input.value])
      )
    }

    it("submits a real hidden POST form carrying the coordinates and CSRF token", () => {
      document.head.innerHTML = '<meta name="csrf-token" content="tok-123">'

      submitQuickMark("/spots/quick", 27.7712345, -82.6398765)

      const form = document.body.querySelector("form")
      expect(form.getAttribute("method")).toBe("post")
      expect(form.getAttribute("action")).toBe("/spots/quick")
      expect(form.hidden).toBe(true)
      // Full precision goes to the server; nothing is rounded client-side.
      expect(fields(form)).toEqual({
        authenticity_token: "tok-123",
        lat: "27.7712345",
        long: "-82.6398765",
      })
      expect([...form.querySelectorAll("input")].every((input) => input.type === "hidden")).toBe(true)
    })

    it("submits through requestSubmit exactly once, on the form it attached", () => {
      submitQuickMark("/spots/quick", 1, 2)

      expect(submitSpy).toHaveBeenCalledTimes(1)
      expect(submitSpy.mock.instances[0]).toBe(document.body.querySelector("form"))
    })

    it("keeps a zero coordinate rather than dropping it as falsy", () => {
      submitQuickMark("/spots/quick", 0, 0)

      const values = fields(document.body.querySelector("form"))
      expect(values.lat).toBe("0")
      expect(values.long).toBe("0")
    })

    it("still submits when the page has no CSRF meta tag", () => {
      submitQuickMark("/spots/quick", 1, 2)

      expect(submitSpy).toHaveBeenCalledTimes(1)
      expect(document.body.querySelector("input[name='lat']").value).toBe("1")
    })
  })

  describe("showLocationError", () => {
    let assignSpy

    beforeEach(() => {
      assignSpy = vi.fn()
      vi.stubGlobal("location", { origin: "http://localhost", assign: assignSpy })
      // jsdom's <dialog> support varies by version: provide close() (firing the
      // real "close" event) where it is missing so the handlers under test run.
      if (typeof HTMLDialogElement.prototype.close !== "function") {
        HTMLDialogElement.prototype.close = function close() {
          this.removeAttribute("open")
          this.dispatchEvent(new Event("close"))
        }
      }
    })

    function roles(dialog) {
      return [...dialog.querySelectorAll("button")].map((button) => button.dataset.role)
    }

    function closeAndFlush(dialog) {
      // Browsers fire "close" asynchronously; make it deterministic here.
      if (document.body.contains(dialog)) dialog.dispatchEvent(new Event("close"))
    }

    it("opens a labelled dialog showing the message as text, not markup", () => {
      const dialog = showLocationError("<b>Location is off</b>", { newSpotUrl: "/spots/new" })

      expect(document.body.contains(dialog)).toBe(true)
      expect(dialog.hasAttribute("open")).toBe(true)
      expect(dialog.getAttribute("aria-label")).toBe("Location unavailable")
      expect(dialog.querySelector(".m3-location-dialog__body").textContent).toBe("<b>Location is off</b>")
      expect(dialog.querySelector("b")).toBeNull()
    })

    it("offers manual entry and dismiss on the web, with no Settings button", () => {
      const dialog = showLocationError("nope", { newSpotUrl: "/spots/new" })

      expect(roles(dialog)).toEqual(["manual", "cancel"])
      expect([...dialog.querySelectorAll("button")].every((button) => button.type === "button")).toBe(true)
    })

    it("adds Open Settings between the two when the shell provides a handler", () => {
      const dialog = showLocationError("nope", { newSpotUrl: "/spots/new", onOpenSettings: () => {} })

      expect(roles(dialog)).toEqual(["manual", "settings", "cancel"])
    })

    it("sends the angler to the New Spot form on manual entry and removes the dialog", () => {
      const dialog = showLocationError("nope", { newSpotUrl: "/spots/new" })

      dialog.querySelector("[data-role='manual']").click()
      closeAndFlush(dialog)

      expect(assignSpy).toHaveBeenCalledWith("/spots/new")
      expect(document.body.contains(dialog)).toBe(false)
    })

    it("calls the Settings handler once and does not navigate", () => {
      const onOpenSettings = vi.fn()
      const dialog = showLocationError("nope", { newSpotUrl: "/spots/new", onOpenSettings })

      dialog.querySelector("[data-role='settings']").click()
      closeAndFlush(dialog)

      expect(onOpenSettings).toHaveBeenCalledTimes(1)
      expect(assignSpy).not.toHaveBeenCalled()
      expect(document.body.contains(dialog)).toBe(false)
    })

    it("dismisses on Not now without navigating", () => {
      const dialog = showLocationError("nope", { newSpotUrl: "/spots/new" })

      dialog.querySelector("[data-role='cancel']").click()
      closeAndFlush(dialog)

      expect(assignSpy).not.toHaveBeenCalled()
      expect(document.body.contains(dialog)).toBe(false)
    })

    it("dismisses on a backdrop click but not on a click inside the dialog", () => {
      const dialog = showLocationError("nope", { newSpotUrl: "/spots/new" })
      const closeSpy = vi.spyOn(dialog, "close")

      dialog.querySelector(".m3-location-dialog__body").click()
      expect(closeSpy).not.toHaveBeenCalled()

      dialog.click()
      expect(closeSpy).toHaveBeenCalledTimes(1)
      expect(assignSpy).not.toHaveBeenCalled()
    })

    it("never navigates or closes on its own", () => {
      const dialog = showLocationError("nope", { newSpotUrl: "/spots/new" })

      expect(assignSpy).not.toHaveBeenCalled()
      expect(document.body.contains(dialog)).toBe(true)
    })
  })
})
