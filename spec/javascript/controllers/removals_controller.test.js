import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import RemovalsController from "../../../app/javascript/controllers/removals_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `<div data-controller="removals" class="flash">Saved!</div>`

describe("removals_controller", () => {
  let element

  beforeEach(async () => {
    vi.useFakeTimers()
    ;({ element } = await mount("removals", RemovalsController, HTML))
  })

  afterEach(() => {
    vi.useRealTimers()
    teardown()
  })

  it("fades out after the delay, then removes itself on transitionend", () => {
    expect(element.classList.contains("fade")).toBe(false)

    vi.advanceTimersByTime(1500)
    expect(element.classList.contains("fade")).toBe(true)
    expect(element.isConnected).toBe(true)

    element.dispatchEvent(new Event("transitionend"))
    expect(element.isConnected).toBe(false)
  })

  it("does not remove before the delay elapses", () => {
    vi.advanceTimersByTime(1000)
    expect(element.classList.contains("fade")).toBe(false)
    expect(element.isConnected).toBe(true)
  })
})
