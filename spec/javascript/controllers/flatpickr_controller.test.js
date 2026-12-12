import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import { mount, teardown } from "../test_helper.js"

// The real flatpickr builds a calendar DOM that jsdom cannot lay out; the
// library is the external boundary here, so capture how the controller
// configures it.
vi.mock("flatpickr", () => ({ default: vi.fn() }))

import flatpickr from "flatpickr"
import FlatpickrController from "../../../app/javascript/controllers/flatpickr_controller.js"

const HTML = `
  <form data-controller="flatpickr">
    <input class="start_date" name="trip[start_date]">
    <input class="end_date" name="trip[end_date]">
  </form>
`

describe("flatpickr_controller", () => {
  beforeEach(async () => {
    flatpickr.mockClear()
    await mount("flatpickr", FlatpickrController, HTML)
  })

  afterEach(() => {
    teardown()
  })

  it("attaches one picker to each of the trip's start and end date fields", () => {
    expect(flatpickr).toHaveBeenCalledTimes(2)
    expect(flatpickr.mock.calls.map(([selector]) => selector)).toEqual([".start_date", ".end_date"])
  })

  it("configures both pickers identically", () => {
    const [[, startOptions], [, endOptions]] = flatpickr.mock.calls

    expect(startOptions).toEqual(endOptions)
  })

  it("refuses past dates and submits a format Rails parses as a datetime", () => {
    const [[, options]] = flatpickr.mock.calls

    expect(options.minDate).toBe("today")
    expect(options.enableTime).toBe(true)
    // altInput shows a friendly date while the real field keeps dateFormat.
    expect(options.altInput).toBe(true)
    expect(options.dateFormat).toBe("Y-m-d H:i")
  })

  it("puts the phone-width native input back into the natural tab order", async () => {
    teardown()
    // flatpickr hands its mobile input tabindex="1", ahead of every other field.
    const mobileInput = Object.assign(document.createElement("input"), { tabIndex: 1 })
    flatpickr.mockReturnValue({ mobileInput })
    await mount("flatpickr", FlatpickrController, HTML)
    flatpickr.mockReset()

    expect(mobileInput.tabIndex).toBe(0)
  })

  it("targets fields that exist in the trip form fixture", () => {
    for (const [selector] of flatpickr.mock.calls) {
      expect(document.querySelector(selector)).not.toBeNull()
    }
  })
})
