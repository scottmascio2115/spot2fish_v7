import { describe, it, expect, vi } from "vitest"
import { frameMissingToVisit } from "../../app/javascript/frame_missing.js"

describe("frameMissingToVisit", () => {
  it("cancels the frame error and promotes the response to a page visit", () => {
    const response = { url: "/users/sign_in" }
    const visit = vi.fn()
    const event = new CustomEvent("turbo:frame-missing", {
      cancelable: true,
      detail: { response, visit },
    })

    frameMissingToVisit(event)

    expect(event.defaultPrevented).toBe(true)
    expect(visit).toHaveBeenCalledWith(response)
  })
})
