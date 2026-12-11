import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import InfiniteScrollController from "../../../app/javascript/controllers/infinite_scroll_controller.js"
import { mount, teardown, flush } from "../test_helper.js"

const URL = "/feed?page=2&seed=7"
const HTML = `
  <div data-controller="infinite-scroll" data-infinite-scroll-url-value="${URL}">
    <span class="m3-infinite-scroll__spinner"></span>
    <a href="${URL}" data-infinite-scroll-target="fallback">Load more</a>
  </div>
`

let observerCallback
let renderStreamMessage

describe("infinite_scroll_controller", () => {
  let element, fallback

  beforeEach(async () => {
    observerCallback = null
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        constructor(cb) { observerCallback = cb }
        observe() {}
        disconnect() {}
      }
    )
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue({ ok: true, text: () => Promise.resolve("<turbo-stream></turbo-stream>") })
    )
    renderStreamMessage = vi.fn()
    window.Turbo = { renderStreamMessage }

    ;({ element } = await mount("infinite-scroll", InfiniteScrollController, HTML))
    fallback = element.querySelector("[data-infinite-scroll-target='fallback']")
  })

  afterEach(() => {
    teardown()
    vi.unstubAllGlobals()
    delete window.Turbo
  })

  const scrollIntoView = () => observerCallback([{ isIntersecting: true }])

  it("hides the no-JS fallback link on connect", () => {
    expect(fallback.hidden).toBe(true)
  })

  it("fetches the next page as a turbo stream when the sentinel scrolls into view", async () => {
    scrollIntoView()

    await vi.waitFor(() => expect(renderStreamMessage).toHaveBeenCalledWith("<turbo-stream></turbo-stream>"))
    expect(fetch).toHaveBeenCalledWith(URL, { headers: { Accept: "text/vnd.turbo-stream.html" } })
  })

  it("does nothing while the sentinel is not intersecting", () => {
    observerCallback([{ isIntersecting: false }])
    expect(fetch).not.toHaveBeenCalled()
  })

  it("loads only once even if intersection fires repeatedly", async () => {
    scrollIntoView()
    scrollIntoView()

    await vi.waitFor(() => expect(renderStreamMessage).toHaveBeenCalled())
    expect(fetch).toHaveBeenCalledTimes(1)
  })
})

describe("infinite_scroll_controller failure handling", () => {
  let element, intersect, observe, disconnect

  const mountSentinel = async (html = HTML) => {
    ;({ element } = await mount("infinite-scroll", InfiniteScrollController, html))
  }

  beforeEach(() => {
    intersect = null
    observe = vi.fn()
    disconnect = vi.fn()
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        constructor(cb) { intersect = () => cb([{ isIntersecting: true }]) }
        observe(...args) { observe(...args) }
        disconnect() { disconnect() }
      }
    )
    renderStreamMessage = vi.fn()
    window.Turbo = { renderStreamMessage }
  })

  afterEach(() => {
    teardown()
    vi.unstubAllGlobals()
    delete window.Turbo
  })

  const okResponse = { ok: true, text: () => Promise.resolve("<turbo-stream></turbo-stream>") }

  it("renders nothing on a server error, then retries the same page on the next scroll", async () => {
    const text = vi.fn(() => Promise.resolve("<h1>500</h1>"))
    vi.stubGlobal("fetch", vi.fn().mockResolvedValueOnce({ ok: false, status: 500, text }).mockResolvedValue(okResponse))
    await mountSentinel()
    expect(observe).toHaveBeenCalledTimes(1)

    intersect()
    await vi.waitFor(() => expect(observe).toHaveBeenCalledTimes(2)) // re-armed
    expect(observe).toHaveBeenLastCalledWith(element)
    expect(text).not.toHaveBeenCalled()
    expect(renderStreamMessage).not.toHaveBeenCalled()

    intersect()
    await vi.waitFor(() => expect(renderStreamMessage).toHaveBeenCalledWith("<turbo-stream></turbo-stream>"))
    expect(fetch).toHaveBeenCalledTimes(2)
    expect(fetch).toHaveBeenLastCalledWith(URL, { headers: { Accept: "text/vnd.turbo-stream.html" } })
  })

  it("re-arms after a network error so a later scroll can retry", async () => {
    vi.stubGlobal("fetch", vi.fn().mockRejectedValueOnce(new TypeError("offline")).mockResolvedValue(okResponse))
    await mountSentinel()

    intersect()
    await vi.waitFor(() => expect(observe).toHaveBeenCalledTimes(2))
    expect(renderStreamMessage).not.toHaveBeenCalled()

    intersect()
    await vi.waitFor(() => expect(renderStreamMessage).toHaveBeenCalledTimes(1))
  })

  it("does not re-observe a sentinel that left the page while its request was failing", async () => {
    let fail
    vi.stubGlobal("fetch", vi.fn(() => new Promise((_resolve, reject) => { fail = reject })))
    await mountSentinel()

    intersect()
    element.remove()
    fail(new TypeError("offline"))
    await flush()
    await flush()

    expect(observe).toHaveBeenCalledTimes(1)
  })

  it("stops observing while a load is in flight and when removed from the page", async () => {
    vi.stubGlobal("fetch", vi.fn(() => new Promise(() => {})))
    await mountSentinel()
    expect(disconnect).not.toHaveBeenCalled()

    intersect()
    expect(disconnect).toHaveBeenCalledTimes(1)

    element.remove()
    await flush()
    expect(disconnect).toHaveBeenCalledTimes(2)
  })

  it("never fetches when the sentinel carries no next-page URL", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(okResponse))
    await mountSentinel('<div data-controller="infinite-scroll"></div>')

    intersect()
    await flush()

    expect(fetch).not.toHaveBeenCalled()
    expect(disconnect).not.toHaveBeenCalled() // keeps watching; nothing was consumed
  })

  it("loads without a fallback link in the sentinel", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(okResponse))
    await mountSentinel('<div data-controller="infinite-scroll" data-infinite-scroll-url-value="/discover?page=3&amp;seed=9&amp;at=1700000000"></div>')

    intersect()

    await vi.waitFor(() => expect(renderStreamMessage).toHaveBeenCalledTimes(1))
    expect(fetch.mock.calls[0][0]).toBe("/discover?page=3&seed=9&at=1700000000")
  })
})
