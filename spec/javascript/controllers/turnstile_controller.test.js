import { describe, it, expect, afterEach, vi } from "vitest"
import TurnstileController from "../../../app/javascript/controllers/turnstile_controller.js"
import { mount, teardown, flush } from "../test_helper.js"

const HTML = `
  <div data-controller="turnstile" data-turnstile-sitekey-value="SITEKEY123"></div>
`

const HTML_NO_KEY = `
  <div data-controller="turnstile"></div>
`

describe("turnstile_controller", () => {
  afterEach(() => {
    teardown()
    delete window.turnstile
    vi.useRealTimers()
  })

  it("renders the widget on connect when the Turnstile script is ready", async () => {
    window.turnstile = { render: vi.fn(() => "widget-1"), remove: vi.fn() }

    const { element } = await mount("turnstile", TurnstileController, HTML)

    expect(window.turnstile.render).toHaveBeenCalledTimes(1)
    expect(window.turnstile.render).toHaveBeenCalledWith(element, { sitekey: "SITEKEY123" })
  })

  it("does nothing when no site key is configured", async () => {
    window.turnstile = { render: vi.fn(), remove: vi.fn() }

    await mount("turnstile", TurnstileController, HTML_NO_KEY)

    expect(window.turnstile.render).not.toHaveBeenCalled()
  })

  it("removes the widget on disconnect", async () => {
    window.turnstile = { render: vi.fn(() => "widget-1"), remove: vi.fn() }
    const { element } = await mount("turnstile", TurnstileController, HTML)

    element.remove() // detaching the element triggers Stimulus disconnect
    await flush()

    expect(window.turnstile.remove).toHaveBeenCalledWith("widget-1")
  })

  it("retries until the Turnstile script global becomes available", async () => {
    vi.useFakeTimers()

    // Script not loaded yet at connect -> the controller schedules a retry.
    const { element } = await mount("turnstile", TurnstileController, HTML)

    window.turnstile = { render: vi.fn(() => "widget-1"), remove: vi.fn() }
    vi.advanceTimersByTime(200)

    expect(window.turnstile.render).toHaveBeenCalledWith(element, { sitekey: "SITEKEY123" })
  })
})
