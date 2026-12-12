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

describe("turnstile_controller script timing and teardown", () => {
  let mounted

  afterEach(async () => {
    mounted?.element.remove()
    await flush()
    mounted = null
    teardown()
    delete window.turnstile
    vi.useRealTimers()
    vi.restoreAllMocks()
  })

  it("keeps polling every 200ms and renders exactly once when the script finally loads", async () => {
    vi.useFakeTimers()
    mounted = await mount("turnstile", TurnstileController, HTML)

    vi.advanceTimersByTime(600)
    expect(vi.getTimerCount()).toBe(1) // still waiting

    window.turnstile = { render: vi.fn(() => "widget-9"), remove: vi.fn() }
    vi.advanceTimersByTime(200)
    expect(window.turnstile.render).toHaveBeenCalledTimes(1)

    vi.advanceTimersByTime(2000)
    expect(window.turnstile.render).toHaveBeenCalledTimes(1)
    expect(vi.getTimerCount()).toBe(0)
  })

  it("stops polling when the form is replaced before the script loads", async () => {
    vi.useFakeTimers()
    mounted = await mount("turnstile", TurnstileController, HTML)
    expect(vi.getTimerCount()).toBe(1)

    mounted.element.remove()
    await flush()
    expect(vi.getTimerCount()).toBe(0)

    // A late script must not render a widget into the detached element.
    window.turnstile = { render: vi.fn(() => "widget-1"), remove: vi.fn() }
    vi.advanceTimersByTime(1000)
    expect(window.turnstile.render).not.toHaveBeenCalled()
    expect(window.turnstile.remove).not.toHaveBeenCalled()
  })

  it("removes a widget that only rendered after a retry", async () => {
    vi.useFakeTimers()
    mounted = await mount("turnstile", TurnstileController, HTML)
    window.turnstile = { render: vi.fn(() => "widget-late"), remove: vi.fn() }
    vi.advanceTimersByTime(200)

    mounted.element.remove()
    await flush()

    expect(window.turnstile.remove).toHaveBeenCalledWith("widget-late")
  })

  it("has nothing to remove when it never rendered (no site key)", async () => {
    window.turnstile = { render: vi.fn(), remove: vi.fn() }
    mounted = await mount("turnstile", TurnstileController, HTML_NO_KEY)

    mounted.element.remove()
    await flush()

    expect(window.turnstile.remove).not.toHaveBeenCalled()
  })

  it("disconnects cleanly when the Turnstile global has gone away", async () => {
    const errors = vi.spyOn(console, "error").mockImplementation(() => {})
    const api = { render: vi.fn(() => "widget-1"), remove: vi.fn() }
    window.turnstile = api
    mounted = await mount("turnstile", TurnstileController, HTML)
    expect(api.render).toHaveBeenCalledTimes(1)

    delete window.turnstile
    mounted.element.remove()
    await flush()

    expect(api.remove).not.toHaveBeenCalled()
    expect(errors).not.toHaveBeenCalled() // Stimulus logs errors thrown from disconnect
  })
})
