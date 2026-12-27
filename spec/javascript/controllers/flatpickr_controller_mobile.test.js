import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import { mount, teardown } from "../test_helper.js"
import FlatpickrController from "../../../app/javascript/controllers/flatpickr_controller.js"

// The real flatpickr (not a mock, unlike flatpickr_controller.test.js), with a
// phone's user agent, so it swaps in the phone's native date-time input the way
// it does for an angler on Android or iOS. Settles whether choosing a date in
// the next year there can hit flatpickr's crash in buildMonthSwitch (S2F-185):
// that crash needs setDate(date, true) with a year change, which only a script
// calls; the native input's change handler calls setDate(value, false).
const HTML = `
  <form data-controller="flatpickr">
    <input class="m3-input start_date" id="trip_start_date" name="trip[start_date]">
    <input class="m3-input end_date" id="trip_end_date" name="trip[end_date]">
  </form>
`

const PHONE = "Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"

// What an angler does on a phone: choose a date and time in the native picker,
// which sets the input's value and fires change.
function chooseOnPhone(field, value) {
  const native = document.querySelector(`input.${field}.flatpickr-mobile`)
  native.value = value
  native.dispatchEvent(new Event("change", { bubbles: true }))
}

describe("flatpickr_controller on a phone", () => {
  let errors

  const recordError = (event) => errors.push(event.error ?? event.message)

  beforeEach(async () => {
    errors = []
    window.addEventListener("error", recordError)
    vi.spyOn(window.navigator, "userAgent", "get").mockReturnValue(PHONE)
    // Late December, so the trip runs into the next year.
    vi.useFakeTimers({ toFake: ["Date"], now: new Date(2026, 11, 30, 10, 0) })
    await mount("flatpickr", FlatpickrController, HTML)
  })

  afterEach(() => {
    teardown()
    window.removeEventListener("error", recordError)
    vi.useRealTimers()
    vi.restoreAllMocks()
  })

  it("gives each date field the phone's native date-time picker", () => {
    for (const field of ["start_date", "end_date"]) {
      expect(document.querySelector(`#trip_${field}`)._flatpickr.isMobile).toBe(true)
      expect(document.querySelector(`input.${field}.flatpickr-mobile`).type).toBe("datetime-local")
    }
  })

  it("saves a start this year and an end next year without throwing", () => {
    chooseOnPhone("start_date", "2026-12-31T09:00")
    chooseOnPhone("end_date", "2027-01-02T09:00")

    expect(errors).toEqual([])
    expect(document.querySelector("#trip_start_date").value).toBe("2026-12-31 09:00")
    expect(document.querySelector("#trip_end_date").value).toBe("2027-01-02 09:00")
  })

  it("saves a trip that lies wholly in the next year", () => {
    chooseOnPhone("start_date", "2027-01-05T06:30")
    chooseOnPhone("end_date", "2027-01-06T18:00")

    expect(errors).toEqual([])
    expect(document.querySelector("#trip_start_date").value).toBe("2027-01-05 06:30")
    expect(document.querySelector("#trip_end_date").value).toBe("2027-01-06 18:00")
  })
})
