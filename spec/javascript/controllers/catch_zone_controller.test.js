import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import CatchZoneController, { fieldTime } from "../../../app/javascript/controllers/catch_zone_controller.js"
import { flush, mount, teardown } from "../test_helper.js"

// S2F-230: the catch form's hidden zone field. The server opens "When?" in UTC;
// the phone turns it into its own time and says which zone that is.
const page = ({ opened = "2026-12-27T04:14", zone = "" } = {}) => `
  <div id="new_catch"><form>
    <input type="hidden" name="catch[caught_at_zone]" value="${zone}" autocomplete="off" data-controller="catch-zone">
    <input type="datetime-local" name="catch[caught_at]" value="${opened}">
  </form></div>`

// What the page has: Material's text field. Its value follows the attribute
// until somebody types, and also after the browser itself has put a value there
// (Back after a full page load), where a plain <input> would not.
class TextField extends HTMLElement {
  static observedAttributes = ["value"]
  value = ""
  attributeChangedCallback(_name, _old, value) { if (!this.dirty) this.value = value }
  type(value) { this.dirty = true; this.value = value }
  formStateRestoreCallback(state) { this.value = state }
}
customElements.define("test-text-field", TextField)

describe("catch_zone_controller", () => {
  let before
  const zone = () => document.querySelector("[type=hidden]")
  const when = () => document.querySelector("[type=datetime-local]")
  const open = (options) => mount("catch-zone", CatchZoneController, page(options))
  function phoneIn(name) {
    process.env.TZ = name
    expect(new Date().getTimezoneOffset()).not.toBe(0)
    expect(Intl.DateTimeFormat().resolvedOptions().timeZone).toBe(name)
  }

  beforeEach(() => { before = process.env.TZ })
  afterEach(() => {
    vi.restoreAllMocks()
    if (before === undefined) delete process.env.TZ
    else process.env.TZ = before
    teardown()
  })

  it.each([
    ["America/Los_Angeles", "2026-12-26T20:14"],
    ["America/New_York", "2026-12-26T23:14"],
    ["Australia/Darwin", "2026-12-27T13:44"],
  ])("opens in the phone's zone: %s", async (name, local) => {
    phoneIn(name)
    await open()
    expect([zone().value, when().value, when().getAttribute("value")]).toEqual([name, local, local])
  })

  it("opens in the phone's zone across a clock change", async () => {
    phoneIn("America/New_York")
    await open({ opened: "2026-11-01T05:30" })
    expect(when().value).toBe("2026-11-01T01:30")
    await open({ opened: "2026-03-08T07:30" })
    expect(when().value).toBe("2026-03-08T03:30")
  })

  it("keeps a time typed before the controller connects", async () => {
    phoneIn("America/Los_Angeles")
    document.body.innerHTML = page()
    const typed = document.querySelector("form")
    when().value = "2026-12-26T18:00"
    await mount("catch-zone", CatchZoneController, "")
    document.body.append(typed)
    await flush()
    expect([zone().value, when().value]).toEqual(["America/Los_Angeles", "2026-12-26T18:00"])
  })

  it("a page brought back with Back is not converted twice", async () => {
    phoneIn("America/Los_Angeles")
    await open()
    const copy = document.querySelector("#new_catch").cloneNode(true) // as Turbo keeps it
    document.querySelector("#new_catch").replaceWith(copy)
    await flush()
    expect([zone().value, when().value]).toEqual(["America/Los_Angeles", "2026-12-26T20:14"])
  })

  describe("with Material's text field", () => {
    const materialPage = () => page().replace('<input type="datetime-local"', '<test-text-field type="datetime-local"')
    // The page as Back finds it: loaded again, with what the browser kept put
    // back before the controller connects.
    async function back(restore) {
      phoneIn("America/Los_Angeles")
      document.body.innerHTML = materialPage()
      const form = document.querySelector("form")
      restore(when())
      await mount("catch-zone", CatchZoneController, "")
      document.body.append(form)
      await flush()
    }

    it("opens in the phone's zone", async () => {
      await back(() => {})
      expect([zone().value, when().value, when().getAttribute("value")])
        .toEqual(["America/Los_Angeles", "2026-12-26T20:14", "2026-12-26T20:14"])
    })

    it.each([
      ["the changed time", "2026-12-25T20:30"],
      ["the time of a form left untouched", "2026-12-26T19:50"],
      ["an emptied When?", ""],
    ])("keeps what the browser put back after a full page load: %s", async (_what, kept) => {
      await back((field) => field.formStateRestoreCallback(kept))
      expect([zone().value, when().value]).toEqual(["America/Los_Angeles", kept])
      expect(when().getAttribute("value")).toBe("2026-12-26T20:14")
    })

    it("keeps what the browser puts back after the controller connected", async () => {
      await back(() => {})
      when().formStateRestoreCallback("2026-12-25T20:30")
      await flush()
      expect([zone().value, when().value]).toEqual(["America/Los_Angeles", "2026-12-25T20:30"])
    })

    it("keeps a time typed before the controller connects", async () => {
      await back((field) => field.type("2026-12-25T20:30"))
      expect([zone().value, when().value]).toEqual(["America/Los_Angeles", "2026-12-25T20:30"])
    })

    it("leaves a page alone that the browser itself kept", async () => {
      await back(() => {})
      when().type("2026-12-25T20:30")
      window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }))
      await flush()
      expect([zone().value, when().value]).toEqual(["America/Los_Angeles", "2026-12-25T20:30"])
    })
  })

  it("leaves a field that has a zone alone", async () => {
    phoneIn("America/Los_Angeles")
    await open({ zone: "America/New_York", opened: "2026-12-26T23:14" })
    expect([zone().value, when().value]).toEqual(["America/New_York", "2026-12-26T23:14"])
  })

  it("does nothing when the browser gives no zone", async () => {
    phoneIn("America/Los_Angeles")
    vi.spyOn(Intl, "DateTimeFormat").mockReturnValue({ resolvedOptions: () => ({ timeZone: undefined }) })
    await open()
    expect([zone().value, when().value]).toEqual(["", "2026-12-27T04:14"])
  })

  // S2F-231: bite mode, where each form that logs a fish has the field.
  describe("on a page of forms", () => {
    const bite = () => mount("catch-zone", CatchZoneController, `<div data-controller="catch-zone">
      <form><input type="hidden" name="caught_at_zone" value=""><input type="hidden" name="bait" value=""></form>
      <form><input type="hidden" name="caught_at_zone" value="America/New_York"></form>
      <form method="get"><input name="bait" value=""></form>
      <form><input type="hidden" name="caught_at_zone" value=""></form></div>`)
    const values = (name) => [...document.getElementsByName(name)].map(({ value }) => value)

    it("fills every blank zone field and nothing else", async () => {
      phoneIn("America/Los_Angeles")
      await bite()
      expect(values("caught_at_zone")).toEqual(["America/Los_Angeles", "America/New_York", "America/Los_Angeles"])
      expect(values("bait")).toEqual(["", ""])
    })

    it("fills none when the browser gives no zone", async () => {
      vi.spyOn(Intl, "DateTimeFormat").mockReturnValue({ resolvedOptions: () => ({ timeZone: undefined }) })
      await bite()
      expect(values("caught_at_zone")).toEqual(["", "America/New_York", ""])
    })
  })

  it("fieldTime is UTC for a form without a zone", () => {
    phoneIn("America/Los_Angeles")
    const moment = new Date("2026-06-01T06:00:20Z")
    expect([fieldTime(moment, "America/Los_Angeles"), fieldTime(moment, "")]).toEqual(["2026-05-31T23:00", "2026-06-01T06:00"])
  })
})
