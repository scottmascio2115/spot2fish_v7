import { describe, it, expect, beforeAll, beforeEach, afterEach, vi } from "vitest"

const popstate = (state) => window.dispatchEvent(new PopStateEvent("popstate", { state }))
const scroll = () => document.dispatchEvent(new Event("scroll", { bubbles: true }))
const beforeRender = () => document.documentElement.dispatchEvent(new CustomEvent("turbo:before-render", { bubbles: true }))
const turboState = { turbo: { restorationIdentifier: "list", restorationIndex: 0 } }

describe("restore_scroll", () => {
  // Stands in for Turbo, which listens on window and saves what it hears.
  const saved = vi.fn()

  // Turbo's listener is there first, as in application.js.
  beforeAll(async () => {
    window.addEventListener("scroll", saved, false)
    await import("../../app/javascript/restore_scroll.js")
  })

  beforeEach(() => saved.mockClear())
  afterEach(() => beforeRender())

  it("leaves scrolling alone until somebody goes Back", () => {
    scroll()
    expect(saved).toHaveBeenCalledTimes(1)
  })

  it("drops a scroll event that arrives between Back and the restored page", () => {
    popstate(turboState)
    scroll()
    scroll()
    expect(saved).not.toHaveBeenCalled()
  })

  it("records scrolling again once the restored page renders", () => {
    popstate(turboState)
    scroll()
    beforeRender()
    scroll()
    expect(saved).toHaveBeenCalledTimes(1)
  })

  it.each([["no state", null], ["another script's state", { other: 1 }]])(
    "keeps recording after a Back or Forward that Turbo does not handle (%s)", (_name, state) => {
      popstate(state)
      scroll()
      expect(saved).toHaveBeenCalledTimes(1)
    })
})
