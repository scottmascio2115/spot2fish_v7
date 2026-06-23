import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import SpotSearchController from "../../../app/javascript/controllers/spot_search_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `
  <form data-controller="spot-search" data-action="input->spot-search#debouncedSubmit">
    <input name="query" />
  </form>
`

describe("spot_search_controller", () => {
  let element

  beforeEach(async () => {
    vi.useFakeTimers()
    ;({ element } = await mount("spot-search", SpotSearchController, HTML))
    element.requestSubmit = vi.fn()
  })

  afterEach(() => {
    vi.useRealTimers()
    teardown()
  })

  it("submits immediately on submit()", () => {
    element.querySelector("input").dispatchEvent(new Event("input", { bubbles: true }))
    // debounced: nothing yet
    expect(element.requestSubmit).not.toHaveBeenCalled()
    vi.advanceTimersByTime(300)
    expect(element.requestSubmit).toHaveBeenCalledTimes(1)
  })

  it("debounces rapid input into a single submit", () => {
    const input = element.querySelector("input")
    input.dispatchEvent(new Event("input", { bubbles: true }))
    vi.advanceTimersByTime(100)
    input.dispatchEvent(new Event("input", { bubbles: true }))
    vi.advanceTimersByTime(100)
    input.dispatchEvent(new Event("input", { bubbles: true }))
    vi.advanceTimersByTime(300)

    expect(element.requestSubmit).toHaveBeenCalledTimes(1)
  })
})
