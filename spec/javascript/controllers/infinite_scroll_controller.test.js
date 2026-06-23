import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import InfiniteScrollController from "../../../app/javascript/controllers/infinite_scroll_controller.js"
import { mount, teardown } from "../test_helper.js"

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
