import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import * as Turbo from "@hotwired/turbo"
import { frameMissingToVisit } from "../../app/javascript/frame_missing.js"

// These run the REAL Turbo runtime the app bundles (no mocks of Turbo itself),
// so they pin the parts of Turbo's behaviour this app builds on. They exist
// because a Turbo major upgrade changes that runtime under otherwise untouched
// app code: every assertion here is a contract some app file depends on.

// jsdom has no layout engine; <turbo-frame> only needs the constructor to exist.
if (!globalThis.IntersectionObserver) {
  globalThis.IntersectionObserver = class {
    observe() {}
    unobserve() {}
    disconnect() {}
  }
}

if (!globalThis.CSS) globalThis.CSS = {}
if (!globalThis.CSS.escape) globalThis.CSS.escape = (value) => String(value).replace(/([^\w-])/g, "\\$1")

// Turbo builds request headers as a plain object in some paths and a Headers
// instance in others; read either.
const header = (options, name) =>
  options.headers instanceof Headers ? options.headers.get(name) : options.headers[name]

const html = (body, head = "") =>
  `<!DOCTYPE html><html><head>${head}</head><body>${body}</body></html>`

function respondWith(body, { status = 200, url = "http://localhost:3000/next", redirected = false } = {}) {
  const response = new Response(body, { status, headers: { "Content-Type": "text/html; charset=utf-8" } })
  Object.defineProperty(response, "url", { value: url })
  Object.defineProperty(response, "redirected", { value: redirected })
  return response
}

const tick = (ms = 0) => new Promise((resolve) => setTimeout(resolve, ms))

async function waitFor(check, timeout = 1000) {
  const deadline = Date.now() + timeout
  while (Date.now() < deadline) {
    if (check()) return
    await tick(5)
  }
  throw new Error("condition not met in time")
}

function setPrefetchMeta(content) {
  document.head.querySelectorAll('meta[name="turbo-prefetch"]').forEach((meta) => meta.remove())
  if (content === null) return
  const meta = document.createElement("meta")
  meta.name = "turbo-prefetch"
  meta.content = content
  document.head.append(meta)
}

function hover(link) {
  link.dispatchEvent(new MouseEvent("mouseenter", { bubbles: false }))
}

describe("Turbo runtime contracts the app depends on", () => {
  let fetchMock

  beforeEach(() => {
    window.history.replaceState({}, "", "http://localhost:3000/feed")
    document.body.innerHTML = ""
    fetchMock = vi.fn(() => Promise.resolve(respondWith(html("<p>next</p>"))))
    vi.stubGlobal("fetch", fetchMock)
    window.fetch = fetchMock
    Turbo.start()
  })

  afterEach(() => {
    setPrefetchMeta(null)
    vi.unstubAllGlobals()
  })

  it("is the Turbo 8 line, the first with the stale-session-cookie fix", () => {
    // Guards against a lockfile regression silently reintroducing Turbo 7.
    expect(typeof Turbo.config).toBe("object")
    expect(typeof Turbo.morphElements).toBe("function")
  })

  describe("hover prefetch", () => {
    // Long enough for Turbo's 100ms hover delay to have fired the request.
    const PAST_HOVER_DELAY = 180

    it("issues no request for a hovered link while layouts/_turbo_meta switches it off", async () => {
      setPrefetchMeta("false")
      document.body.innerHTML = '<a id="skipper" href="/ai/fishing_guide">Skipper</a>'

      hover(document.getElementById("skipper"))
      await tick(PAST_HOVER_DELAY)

      expect(fetchMock).not.toHaveBeenCalled()
    })

    it("would otherwise fetch the hovered page (proves the test above can fail)", async () => {
      setPrefetchMeta(null)
      document.body.innerHTML = '<a id="skipper" href="/ai/fishing_guide">Skipper</a>'

      hover(document.getElementById("skipper"))
      await waitFor(() => fetchMock.mock.calls.length > 0)

      const [url, options] = fetchMock.mock.calls[0]
      expect(String(url)).toBe("http://localhost:3000/ai/fishing_guide")
      expect(header(options, "X-Sec-Purpose")).toBe("prefetch")
    })

    it("never prefetches state-changing links even with prefetch on", async () => {
      setPrefetchMeta(null)
      document.body.innerHTML = `
        <a id="signout" href="/users/sign_out" data-turbo-method="delete">Sign out</a>
        <a id="delete" href="/spots/1" data-turbo-method="delete" data-turbo-confirm="Sure?">Delete</a>
        <a id="more" href="/feed?page=2" data-turbo-stream="true">Load more</a>`

      for (const id of ["signout", "delete", "more"]) hover(document.getElementById(id))
      await tick(PAST_HOVER_DELAY)

      expect(fetchMock).not.toHaveBeenCalled()
    })
  })

  // The shared-catch page (views/catch_shares) sets turbo-root to /c, so a link
  // from it is an ordinary full page load and not a Turbo visit.
  describe("turbo-root (layouts/_turbo_meta)", () => {
    const click = (href) => {
      document.body.innerHTML = `<a id="go" href="${href}">Go</a>`
      const visits = []
      const onVisit = (event) => {
        visits.push(event.detail.url)
        event.preventDefault()
      }
      const stopLoad = (event) => event.preventDefault() // jsdom cannot navigate
      document.addEventListener("turbo:before-visit", onVisit)
      // Added mid-dispatch so it runs after Turbo's own window listener.
      const afterTurbo = () => window.addEventListener("click", stopLoad, { once: true })
      document.addEventListener("click", afterTurbo, { once: true })
      document.getElementById("go").click()
      document.removeEventListener("turbo:before-visit", onVisit)
      return visits
    }

    afterEach(() => document.head.querySelectorAll('meta[name="turbo-root"]').forEach((meta) => meta.remove()))

    it("leaves links outside the root to the browser", () => {
      expect(click("/?ref=catch_share")).toHaveLength(1)

      document.head.insertAdjacentHTML("beforeend", '<meta name="turbo-root" content="/c">')
      expect(click("/?ref=catch_share")).toEqual([])
      expect(click("/catches")).toEqual([])
    })
  })

  describe("turbo:frame-missing (frame_missing.js)", () => {
    it("hands the handler a response and a visit function, and suppresses \"Content missing\"", async () => {
      // A like/comment form inside a card frame whose submission is answered by
      // a full page without that frame (e.g. an expired session -> sign-in).
      fetchMock.mockImplementation(() =>
        Promise.resolve(respondWith(html("<h1>Log in</h1>"), { url: "http://localhost:3000/users/sign_in" })))
      document.body.innerHTML = '<turbo-frame id="post_1"><a id="go" href="/posts/1">Open</a></turbo-frame>'

      const seen = []
      const visits = []
      const listener = (event) => {
        seen.push({ hasResponse: event.detail.response instanceof Response, visit: typeof event.detail.visit })
        // Swap in a recorder: a real page visit cannot complete under jsdom.
        const original = event.detail.visit
        event.detail.visit = (response) => visits.push(response.url)
        frameMissingToVisit(event)
        event.detail.visit = original
      }
      document.addEventListener("turbo:frame-missing", listener)

      try {
        document.getElementById("post_1").src = "http://localhost:3000/posts/1"
        await waitFor(() => seen.length > 0)
      } finally {
        document.removeEventListener("turbo:frame-missing", listener)
      }

      expect(seen[0]).toEqual({ hasResponse: true, visit: "function" })
      expect(visits).toEqual(["http://localhost:3000/users/sign_in"])
      await tick(20)
      expect(document.getElementById("post_1").textContent).not.toMatch(/Content missing/)
    })
  })

  describe("Turbo.renderStreamMessage (infinite_scroll_controller.js)", () => {
    it("applies append, replace and remove actions from a stream payload", async () => {
      window.Turbo = Turbo
      document.body.innerHTML = `
        <div id="feed_items"><article id="a">A</article></div>
        <div id="sentinel">old sentinel</div>
        <div id="gone">x</div>`

      window.Turbo.renderStreamMessage(`
        <turbo-stream action="append" target="feed_items"><template><article id="b">B</article></template></turbo-stream>
        <turbo-stream action="replace" target="sentinel"><template><div id="sentinel">next sentinel</div></template></turbo-stream>
        <turbo-stream action="remove" target="gone"></turbo-stream>`)

      await waitFor(() => document.getElementById("b") && !document.getElementById("gone"))
      expect([...document.querySelectorAll("#feed_items article")].map((el) => el.id)).toEqual(["a", "b"])
      expect(document.getElementById("sentinel").textContent).toBe("next sentinel")
    })
  })

  describe("fetch lifecycle events (application.js spinner)", () => {
    it("fires before-fetch-request then before-fetch-response for a frame navigation", async () => {
      fetchMock.mockImplementation(() =>
        Promise.resolve(respondWith(html('<turbo-frame id="spots">loaded</turbo-frame>'))))
      document.body.innerHTML = '<turbo-frame id="spots"></turbo-frame>'
      const events = []
      const record = (event) => events.push(event.type)
      document.addEventListener("turbo:before-fetch-request", record)
      document.addEventListener("turbo:before-fetch-response", record)
      document.addEventListener("turbo:frame-load", record)

      try {
        document.getElementById("spots").src = "http://localhost:3000/spots"
        await waitFor(() => events.includes("turbo:frame-load"))
      } finally {
        document.removeEventListener("turbo:before-fetch-request", record)
        document.removeEventListener("turbo:before-fetch-response", record)
        document.removeEventListener("turbo:frame-load", record)
      }

      expect(events).toEqual(["turbo:before-fetch-request", "turbo:before-fetch-response", "turbo:frame-load"])
      expect(document.getElementById("spots").textContent).toBe("loaded")
    })
  })

  describe("form submissions", () => {
    it("sends data-turbo-method links as that method and asks data-turbo-confirm first", async () => {
      const confirm = vi.fn(() => Promise.resolve(false))
      Turbo.config.forms.confirm = confirm
      document.body.innerHTML =
        '<a id="delete" href="/spots/1" data-turbo-method="delete" data-turbo-confirm="Delete this spot?">Delete</a>'

      document.getElementById("delete").click()
      await waitFor(() => confirm.mock.calls.length > 0)
      await tick(20)

      expect(confirm.mock.calls[0][0]).toBe("Delete this spot?")
      expect(fetchMock).not.toHaveBeenCalled() // declined: nothing is sent

      confirm.mockImplementation(() => Promise.resolve(true))
      fetchMock.mockImplementation(() => Promise.resolve(new Response(null, { status: 204 })))
      document.getElementById("delete").click()
      await waitFor(() => fetchMock.mock.calls.length > 0)

      const [url, options] = fetchMock.mock.calls[0]
      expect(String(url)).toBe("http://localhost:3000/spots/1")
      expect(options.method).toBe("DELETE")
    })

    it("announces submit-start and submit-end (file_preview_controller.js button spinner)", async () => {
      fetchMock.mockImplementation(() => {
        const response = new Response(
          '<turbo-stream action="append" target="out"><template><i id="ok"></i></template></turbo-stream>',
          { status: 200, headers: { "Content-Type": "text/vnd.turbo-stream.html; charset=utf-8" } })
        Object.defineProperty(response, "url", { value: "http://localhost:3000/posts" })
        return Promise.resolve(response)
      })
      document.body.innerHTML = `
        <div id="out"></div>
        <form id="composer" action="/posts" method="post"><input name="post[body]" value="hi"><button id="send">Post</button></form>`
      const events = []
      const record = (event) => events.push([event.type, event.detail.success])
      document.addEventListener("turbo:submit-start", record)
      document.addEventListener("turbo:submit-end", record)

      try {
        document.getElementById("send").click()
        await waitFor(() => events.length === 2)
      } finally {
        document.removeEventListener("turbo:submit-start", record)
        document.removeEventListener("turbo:submit-end", record)
      }

      expect(events).toEqual([["turbo:submit-start", undefined], ["turbo:submit-end", true]])
      expect(header(fetchMock.mock.calls[0][1], "Accept")).toMatch(/text\/vnd\.turbo-stream\.html/)
      await waitFor(() => document.getElementById("ok"))
    })
  })

  // The iOS shell (hotwire-native-ios, pinned to 1.2.x in ios/) injects its own
  // adapter script into the webview and drives THIS Turbo through the members
  // below (Source/Turbo/WebView/turbo.js at tag 1.2.2). Swift tests never load
  // the web bundle, so this is where a Turbo release that renames or drops one
  // of them is caught.
  describe("Hotwire Native adapter surface (hotwire-native-ios 1.2.x)", () => {
    const browserAdapter = Turbo.session.adapter

    afterEach(() => {
      Turbo.registerAdapter(browserAdapter)
    })

    it("still exposes every Turbo member the native adapter calls", () => {
      expect(typeof Turbo.registerAdapter).toBe("function")
      expect(typeof Turbo.navigator.startVisit).toBe("function")
      expect(typeof Turbo.navigator.locationWithActionIsSamePage).toBe("function")
      expect(typeof Turbo.navigator.view.scrollToAnchorFromLocation).toBe("function")
      expect(Turbo.navigator.location).toBeInstanceOf(URL)
      expect(typeof Turbo.navigator.restorationIdentifier).toBe("string")
      expect(typeof Turbo.session.clearCache).toBe("function")
      expect(typeof Turbo.session.view.cacheSnapshot).toBe("function")
    })

    it("proposes link clicks to the registered adapter instead of visiting", async () => {
      const proposals = []
      const prefetchChecks = []
      Turbo.registerAdapter({
        visitProposedToLocation: (location, options) => proposals.push([location.href, options.action]),
        // The native adapter answers false: taps must not double-fetch.
        linkPrefetchingIsEnabledForLocation: (location) => { prefetchChecks.push(location.href); return false },
      })
      document.body.innerHTML = '<a id="spots" href="/spots">Spots</a>'

      hover(document.getElementById("spots"))
      document.getElementById("spots").click()
      await tick(180)

      expect(proposals).toEqual([["http://localhost:3000/spots", "advance"]])
      expect(prefetchChecks).toEqual(["http://localhost:3000/spots"])
      expect(fetchMock).not.toHaveBeenCalled()
    })

    it("hands the adapter a visit it can drive step by step", async () => {
      const calls = []
      let started
      Turbo.registerAdapter({
        visitProposedToLocation() {},
        visitStarted(visit) {
          started = visit
          calls.push("visitStarted")
        },
        visitRequestStarted: () => calls.push("visitRequestStarted"),
        visitRequestCompleted: () => calls.push("visitRequestCompleted"),
        visitRequestFailedWithStatusCode: () => calls.push("visitRequestFailed"),
        visitRequestFinished: () => calls.push("visitRequestFinished"),
        visitRendered: () => calls.push("visitRendered"),
        visitCompleted: () => calls.push("visitCompleted"),
        pageInvalidated() {},
      })

      Turbo.navigator.startVisit("http://localhost:3000/spots", "restoration-id", { action: "advance" })

      expect(calls).toEqual(["visitStarted"])
      expect(typeof started.identifier).toBe("string")
      expect(started.restorationIdentifier).toBe("restoration-id")
      expect(started.location.href).toBe("http://localhost:3000/spots")
      expect(started.hasCachedSnapshot()).toBe(false)
      for (const method of ["issueRequest", "changeHistory", "loadCachedSnapshot", "loadResponse", "cancel"]) {
        expect(typeof started[method]).toBe("function")
      }

      started.issueRequest()
      await waitFor(() => calls.includes("visitRequestFinished") && calls.includes("visitRequestCompleted"))
      expect(calls.slice(0, 2)).toEqual(["visitStarted", "visitRequestStarted"])
      expect(calls).not.toContain("visitRequestFailed")
      expect(String(fetchMock.mock.calls[0][0])).toBe("http://localhost:3000/spots")
      started.cancel()
    })
  })
})
