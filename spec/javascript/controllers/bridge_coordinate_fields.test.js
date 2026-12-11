import { describe, it, expect, afterEach, beforeEach } from "vitest"
import { setCoordinate } from "../../../app/javascript/controllers/bridge/coordinate_fields.js"

// setCoordinate is how the native map picker and "use my location" write a
// spot's coordinates into the form. The bridge controller tests assert on the
// resulting value only; this pins the helper's whole contract.
describe("bridge/coordinate_fields setCoordinate", () => {
  let field, events

  beforeEach(() => {
    document.body.innerHTML = '<form><input id="lat" readonly value="1.5"></form>'
    field = document.getElementById("lat")
    events = []
    // Listen on the form (rebuilt per test) to prove the events bubble.
    const form = document.querySelector("form")
    form.addEventListener("input", (event) => events.push(["input", event.target.value]))
    form.addEventListener("change", (event) => events.push(["change", event.target.value]))
  })

  afterEach(() => {
    document.body.innerHTML = ""
  })

  it("writes the value, even into a readonly field", () => {
    setCoordinate(field, 27.7712345)

    expect(field.value).toBe("27.7712345")
  })

  it("dispatches bubbling input then change, after the value is set", () => {
    setCoordinate(field, -82.64)

    expect(events).toEqual([
      ["input", "-82.64"],
      ["change", "-82.64"],
    ])
  })

  it("flashes the field, and flashes again on a repeated pick", () => {
    setCoordinate(field, 1)
    expect(field.classList.contains("m3-pulse")).toBe(true)

    setCoordinate(field, 2)
    expect(field.classList.contains("m3-pulse")).toBe(true)
    expect(field.className.match(/m3-pulse/g)).toHaveLength(1)
    expect(field.value).toBe("2")
  })

  it("keeps a zero coordinate rather than treating it as empty", () => {
    setCoordinate(field, 0)

    expect(field.value).toBe("0")
    expect(events).toHaveLength(2)
  })

  it("is a no-op when the form has no such field", () => {
    expect(() => setCoordinate(null, 12.3)).not.toThrow()
    expect(() => setCoordinate(undefined, 12.3)).not.toThrow()
    expect(events).toEqual([])
  })
})
