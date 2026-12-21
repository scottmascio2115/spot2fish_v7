import { describe, it, expect, afterEach, vi } from "vitest"
import BlogViewController from "../../../app/javascript/controllers/blog_view_controller.js"
import { mount, teardown } from "../test_helper.js"

const page = (url = "/blog/a-post/views") =>
  `<article data-controller="blog-view" data-blog-view-url-value="${url}"><h1>A post</h1></article>`

describe("blog_view_controller", () => {
  afterEach(() => {
    teardown()
    vi.unstubAllGlobals()
    document.documentElement.removeAttribute("data-turbo-preview")
  })

  it("sends one beacon to its url when the page connects", async () => {
    const sendBeacon = vi.fn(() => true)
    vi.stubGlobal("navigator", { webdriver: false, sendBeacon })
    const fetchSpy = vi.fn()
    vi.stubGlobal("fetch", fetchSpy)

    await mount("blog-view", BlogViewController, page())

    expect(sendBeacon).toHaveBeenCalledTimes(1)
    expect(sendBeacon).toHaveBeenCalledWith("/blog/a-post/views")
    expect(fetchSpy).not.toHaveBeenCalled()
  })

  it("falls back to a keepalive POST when the beacon is refused", async () => {
    vi.stubGlobal("navigator", { webdriver: false, sendBeacon: vi.fn(() => false) })
    const fetchSpy = vi.fn(() => Promise.resolve())
    vi.stubGlobal("fetch", fetchSpy)

    await mount("blog-view", BlogViewController, page("/blog/views"))

    expect(fetchSpy).toHaveBeenCalledWith("/blog/views", expect.objectContaining({ method: "POST", keepalive: true }))
  })

  it("sends nothing from a browser driven by automation", async () => {
    const sendBeacon = vi.fn(() => true)
    vi.stubGlobal("navigator", { webdriver: true, sendBeacon })
    const fetchSpy = vi.fn()
    vi.stubGlobal("fetch", fetchSpy)

    await mount("blog-view", BlogViewController, page())

    expect(sendBeacon).not.toHaveBeenCalled()
    expect(fetchSpy).not.toHaveBeenCalled()
  })

  it("sends nothing from a Turbo preview", async () => {
    document.documentElement.setAttribute("data-turbo-preview", "")
    const sendBeacon = vi.fn(() => true)
    vi.stubGlobal("navigator", { webdriver: false, sendBeacon })

    await mount("blog-view", BlogViewController, page())

    expect(sendBeacon).not.toHaveBeenCalled()
  })
})
