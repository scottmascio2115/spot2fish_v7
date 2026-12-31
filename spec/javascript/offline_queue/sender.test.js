import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import { currentQueue, newItem } from "../../../app/javascript/offline_queue/queue.js"
import { Sender } from "../../../app/javascript/offline_queue/sender.js"
import { ANGLER, fakeServer, formCatch, inAnotherTab, noSignal, online, reply, signedIn } from "./support.js"

const START = new Date("2026-06-01T06:00:00.000Z")
let clock = 0

describe("offline queue sender", () => {
  let queue, sender, server, listeners

  // Each fish a millisecond after the last, so the order is the tap order.
  const keep = (changes = {}) => {
    vi.setSystemTime(START.getTime() + (clock += 1))
    const item = { ...newItem({ fishId: "1", fishName: "Bluegill", spotId: "3", bait: "Worm" }), ...changes }
    queue.add(item)
    return item
  }
  const start = () => {
    for (const target of [document, window]) {
      const add = target.addEventListener.bind(target)
      vi.spyOn(target, "addEventListener").mockImplementation((type, listener) => {
        listeners.push([target, type, listener])
        add(type, listener)
      })
    }
    sender.start()
  }
  const visibility = (state) => {
    vi.spyOn(document, "visibilityState", "get").mockReturnValue(state)
    document.dispatchEvent(new Event("visibilitychange"))
  }
  const settle = () => vi.advanceTimersByTimeAsync(0)
  // jsdom raises its storage events from timers of its own: let those run out.
  const timersLeft = async () => { await vi.advanceTimersByTimeAsync(1); return vi.getTimerCount() }
  const sentUuids = () => server.calls.map(({ body }) => body.client_uuid)

  beforeEach(() => {
    clock = 0
    listeners = []
    vi.useFakeTimers({ now: START })
    localStorage.clear()
    signedIn()
    server = fakeServer()
    queue = currentQueue()
    sender = new Sender()
  })

  afterEach(() => {
    for (const [target, type, listener] of listeners) target.removeEventListener(type, listener)
    vi.useRealTimers()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    localStorage.clear()
    document.head.innerHTML = ""
  })

  it("sends one fish as JSON that names it, the angler and the page's token", async () => {
    const item = keep()
    await sender.take(item)

    const [{ url, method, body, options }] = server.calls
    expect([url, method, options.redirect]).toEqual(["/catches/bite", "POST", "manual"])
    expect(options.headers).toEqual({ Accept: "application/json", "Content-Type": "application/json", "X-CSRF-Token": "token-1" })
    expect(body).toEqual({ client_uuid: item.uuid, angler_id: ANGLER, spot_id: "3", fish_id: "1", bait: "Worm",
      caught_at: item.caught_at })
    expect(queue.list()).toEqual([])
  })

  it("sends without a token when the page has none", async () => {
    document.querySelector('meta[name="csrf-token"]').remove()
    await sender.take(keep())
    expect(server.calls[0].options.headers["X-CSRF-Token"]).toBe("")
    expect(queue.list()).toEqual([])
  })

  describe("removes an item only for a confirmed uuid", () => {
    const uuidOf = ({ body }) => body.client_uuid

    it.each(["saved", "already_saved"])("%s with its uuid: gone from the phone", async (result) => {
      server.next.push((call) => reply(200, { client_uuid: uuidOf(call), result }))
      await sender.take(keep())
      expect(queue.list()).toEqual([])
    })

    it.each([
      ["another fish's uuid", () => reply(200, { client_uuid: "5d3c1f9a-2b7e-4e0b-8a44-c1d2e3f4a5b6", result: "saved" }), "http_200"],
      ["no uuid", () => reply(200, { result: "saved" }), "http_200"],
      ["an undo's answer", (call) => reply(200, { client_uuid: uuidOf(call), result: "removed" }), "http_200"],
      ["saved with an error status", (call) => reply(500, { client_uuid: uuidOf(call), result: "saved" }), "http_500"],
      ["a redirect", () => ({ ok: false, status: 0, type: "opaqueredirect", text: async () => "" }), "http_0"],
      ["a sign-in page", () => reply(200, "<html>Sign in</html>"), "http_200"],
      ["JSON null", () => reply(200, "null"), "http_200"],
      ["an expired session", () => reply(401, { error: "You need to sign in or sign up before continuing." }), "http_401"],
      ["a refusal in prose", (call) => reply(422, { client_uuid: uuidOf(call), error: "Not <b>now</b>" }), "http_422"],
      ["a refusal", (call) => reply(422, { client_uuid: uuidOf(call), error: "too_old" }), "too_old"],
      ["a server error", () => reply(500, "oops"), "http_500"],
      ["too many requests", () => reply(429, "slow down"), null],
      ["no signal", noSignal, null],
      ["a reply cut off", () => ({ ok: true, status: 200, text: async () => noSignal() }), null],
    ])("%s: still waiting", async (_name, answer, error) => {
      server.next.push(answer)
      const item = keep()
      await sender.take(item)
      expect(queue.list()).toEqual([{ ...item, attempted: true, error }])
    })

    it("no answer in 15 seconds: still waiting, and the request is given up", async () => {
      let signal
      server.next.push(({ options }) => new Promise((_resolve, reject) => {
        signal = options.signal
        signal.addEventListener("abort", () => reject(signal.reason))
      }))
      const item = keep()
      const sending = sender.take(item)
      await vi.advanceTimersByTimeAsync(14_999)
      expect(signal.aborted).toBe(false)
      await vi.advanceTimersByTimeAsync(1)
      await sending
      expect(signal.aborted).toBe(true)
      expect(queue.list()).toHaveLength(1)
      expect(sender.noSignal).toBe(true)
    })

    it("an undo leaves the phone only when the server says removed", async () => {
      const item = keep({ attempted: true, undone: true })
      server.next.push((call) => reply(200, { client_uuid: uuidOf(call), result: "already_saved" }))
      await sender.wake()
      expect(queue.find(item.uuid)).toMatchObject({ undone: true })
      await sender.wake()
      expect(queue.list()).toEqual([])
    })
  })

  describe("late", () => {
    it("is not said on the first attempt of a tap made with signal", async () => {
      await sender.take(keep())
      expect(server.calls[0].body).not.toHaveProperty("late")
    })

    it("is said on every later attempt", async () => {
      server.next.push(noSignal)
      await sender.take(keep())
      await sender.wake()
      expect(server.calls.map(({ body }) => body.late)).toEqual([undefined, 1])
    })

    it("is said on the first attempt of a tap made with no signal, however soon it is sent", async () => {
      online(false)
      await sender.take(keep())
      expect(server.calls).toEqual([])
      expect(queue.list()[0].attempted).toBe(false)
      online(true)
      await sender.wake()
      expect(server.calls.map(({ body }) => body.late)).toEqual([1])
    })

    it("is said for a fish that waited behind another or on a closed page", async () => {
      keep()
      vi.advanceTimersByTime(2_001)
      await sender.wake()
      expect(server.calls[0].body.late).toBe(1)
    })
  })

  it("adds the page's since only for fish from the page's spot, and tells the page", async () => {
    const page = { spotId: "3", since: "1780000000", confirmed: vi.fn(), changed: vi.fn() }
    sender.page = page
    const here = keep()
    const elsewhere = keep({ spot_id: "4" })
    await sender.wake()

    expect(server.calls.map(({ body }) => body.since)).toEqual(["1780000000", undefined])
    expect(page.confirmed.mock.calls.map(([item, answer]) => [item.uuid, answer.result]))
      .toEqual([[here.uuid, "saved"], [elsewhere.uuid, "saved"]])
    expect(page.changed).toHaveBeenCalled()
  })

  it("a refused fish keeps its code and the next one is sent", async () => {
    const first = keep()
    keep()
    server.next.push(({ body }) => reply(404, { client_uuid: body.client_uuid, error: "spot_gone" }))
    await sender.wake()
    expect(server.calls).toHaveLength(2)
    expect(queue.list()).toEqual([{ ...first, attempted: true, error: "spot_gone" }])
  })

  it.each([["no signal", noSignal], ["429", () => reply(429, "")], ["a server error", () => reply(503, "")]])(
    "%s ends the pass until the next trigger", async (_name, answer) => {
      keep()
      keep()
      server.next.push(answer)
      await sender.wake()
      expect(server.calls).toHaveLength(1)
      await sender.wake()
      expect(queue.list()).toEqual([])
    })

  it("a fish the server cannot take never holds up the others or is retried for ever", async () => {
    const poison = keep()
    keep()
    server.fetch.mockImplementation(async (url, options) => {
      const call = { url, method: options.method, body: JSON.parse(options.body) }
      server.calls.push(call)
      return call.body.client_uuid === poison.uuid ? reply(500, "") : server.answer(call)
    })
    await sender.wake()
    await vi.advanceTimersByTimeAsync(10 * 60_000)

    expect(queue.list().map(({ uuid }) => uuid)).toEqual([poison.uuid])
    expect(sentUuids().filter((uuid) => uuid === poison.uuid)).toHaveLength(3)
    expect(await timersLeft()).toBe(0)
    // A page load, the signal or coming back to the page asks once more.
    await sender.wake()
    expect(sentUuids().filter((uuid) => uuid === poison.uuid)).toHaveLength(4)
  })

  it("a refused fish is not asked about again until the angler comes back", async () => {
    keep()
    server.next.push(({ body }) => reply(422, { client_uuid: body.client_uuid, error: "stale_token" }))
    await sender.wake()
    await vi.advanceTimersByTimeAsync(5 * 60_000)
    expect(server.calls).toHaveLength(1)
    await sender.wake()
    expect(queue.list()).toEqual([])
  })

  it("tries every 30 seconds while something waits, until it is sent", async () => {
    keep()
    server.next.push(noSignal, noSignal)
    await sender.wake()
    await vi.advanceTimersByTimeAsync(29_999)
    expect(server.calls).toHaveLength(1)
    await vi.advanceTimersByTimeAsync(1)
    expect(server.calls).toHaveLength(2)
    await vi.advanceTimersByTimeAsync(30_000)
    expect(server.calls).toHaveLength(3)
    expect(queue.list()).toEqual([])
    expect(await timersLeft()).toBe(0)
  })

  it("sends one at a time, and a tap during a pass is sent after it", async () => {
    let release
    server.next.push((call) => new Promise((resolve) => { release = () => resolve(server.answer(call)) }))
    const first = keep()
    const sending = sender.take(first)
    await settle()
    const second = keep()
    sender.take(second)
    await settle()
    expect(sentUuids()).toEqual([first.uuid])
    release()
    await sending
    expect(sentUuids()).toEqual([first.uuid, second.uuid])
  })

  it("a fish undone while it is being sent is taken back when the answer arrives", async () => {
    sender.page = { spotId: "3", since: "1", confirmed: vi.fn(), changed: vi.fn() }
    let release
    server.next.push((call) => new Promise((resolve) => { release = () => resolve(server.answer(call)) }))
    const item = keep()
    const sending = sender.take(item)
    await settle()
    queue.undo(item.uuid)
    release()
    await sending
    expect(server.calls.map(({ method }) => method)).toEqual(["POST", "DELETE"])
    expect(server.logbook.size).toBe(0)
    expect(queue.list()).toEqual([])
    expect(sender.page.confirmed.mock.calls.map(([sent]) => sent.undone)).toEqual([true])
  })

  it("a page of another angler is not told about a fish saved for the one before", async () => {
    sender.page = { spotId: "3", since: "1", confirmed: vi.fn(), changed: vi.fn() }
    keep()
    server.next.push((call) => { signedIn("8"); return server.answer(call) })
    await sender.wake()
    expect(server.logbook.size).toBe(1)
    expect(queue.list()).toEqual([])
    expect(sender.page.confirmed).not.toHaveBeenCalled()

    // Nor when nobody is signed in any more.
    signedIn()
    keep()
    server.next.push((call) => { signedIn(null); return server.answer(call) })
    await sender.wake()
    expect(server.logbook.size).toBe(2)
    expect(sender.page.confirmed).not.toHaveBeenCalled()
  })

  it("skips a fish another tab sent or undid meanwhile, and stops when the angler changes", async () => {
    keep()
    const second = keep()
    keep()
    server.next.push((call) => { queue.remove(second.uuid); return server.answer(call) },
      (call) => { signedIn("8"); return server.answer(call) })
    const last = keep()
    await sender.wake()
    expect(server.calls).toHaveLength(2)
    expect(queue.list().map(({ uuid }) => uuid)).toEqual([last.uuid])
  })

  it("sends only the signed-in angler's items", async () => {
    const mine = keep()
    signedIn("8")
    const theirs = { ...newItem({ fishId: "2", fishName: "Walleye", spotId: "9", bait: "" }), error: "http_401" }
    currentQueue().add(theirs)
    await sender.wake()
    expect(server.calls.map(({ body }) => [body.client_uuid, body.angler_id])).toEqual([[theirs.uuid, "8"]])
    expect(queue.list()).toEqual([mine])
  })

  describe("two tabs", () => {
    const locks = (request) => vi.stubGlobal("navigator", { onLine: true, locks: { request } })

    it("takes turns through a lock", async () => {
      const request = vi.fn((_name, _options, work) => work())
      locks(request)
      await sender.take(keep())
      expect(request.mock.calls.map(([name]) => name)).toEqual(["s2f:catch-queue"])
      expect(queue.list()).toEqual([])
    })

    it("a page that fails to redraw is not mistaken for a tab that never let go", async () => {
      locks(async (_name, _options, work) => work())
      sender.page = { confirmed: () => { throw new Error("no tally here") }, changed: vi.fn() }
      keep()
      const second = keep()
      await expect(sender.wake()).rejects.toThrow("no tally here")
      expect(server.calls).toHaveLength(1)
      expect(queue.list().map(({ uuid }) => uuid)).toEqual([second.uuid])

      sender.page = null
      await sender.wake()
      expect(queue.list()).toEqual([])
    })

    it("goes ahead when a frozen tab never lets go", async () => {
      locks((_name, { signal }) => new Promise((_resolve, reject) => {
        signal.addEventListener("abort", () => reject(signal.reason))
      }))
      const sending = sender.take(keep())
      await vi.advanceTimersByTimeAsync(19_999)
      expect(server.calls).toEqual([])
      await vi.advanceTimersByTimeAsync(1)
      await sending
      expect(queue.list()).toEqual([])
    })
  })

  // How a bite page in another tab knows a saved fish from a refused one that
  // the angler removed: the last error is gone when a confirmed fish leaves.
  it("a fish confirmed after an error leaves the phone without the error", async () => {
    const left = []
    const note = ({ oldValue, newValue }) => { if (newValue === null) left.push(JSON.parse(oldValue)) }
    window.addEventListener("storage", note)
    listeners.push([window, "storage", note])
    const { uuid } = keep()
    server.next.push(() => reply(500, "oops"))
    await sender.wake()
    expect(queue.find(uuid).error).toBe("http_500")
    await inAnotherTab(() => sender.wake())
    expect(left).toMatchObject([{ uuid, attempted: true, undone: false, error: null }])
  })

  describe("a catch the form kept (S2F-203)", () => {
    const keepForm = (changes) => {
      const item = formCatch(changes)
      queue.add(item)
      return item
    }

    it("sends a waiting form catch to POST /catches without the form controller", async () => {
      const item = keepForm({ share: true, size: { length: "18", weight: "3.5" } })
      const tap = keep()
      start()
      expect(sender.page).toBeNull()
      document.dispatchEvent(new Event("turbo:load"))
      await settle()

      const [form, bite] = server.calls
      expect([form.url, form.method, form.options.headers.Accept]).toEqual(["/catches", "POST", "application/json"])
      expect(form.body).toEqual({ client_uuid: item.uuid, angler_id: ANGLER, late: 1, catch: {
        fish_id: "2", spot_id: "3", bait_used: "Senko", length: "18", weight: "3.5", caught_at: "2026-06-01T06:00", public: true } })
      expect([bite.url, bite.body.client_uuid]).toEqual(["/catches/bite", tap.uuid])
      expect(queue.list()).toEqual([])
    })

    it("says so when the catch is not shared, whatever page is open", async () => {
      sender.page = { spotId: "3", since: "1", confirmed: vi.fn(), changed: vi.fn() }
      keepForm()
      await sender.wake()
      expect(server.calls[0].body.catch.public).toBe(false)
      expect(server.calls[0].body).not.toHaveProperty("since")
      expect(server.calls[0].url).toBe("/catches")
    })

    // S2F-231: the server shows the catch on the day it was there. In the body
    // only, where CatchesController and BiteModeController look for it.
    it("sends the zone with a form catch and with a tap", async () => {
      const zone = "America/Los_Angeles"
      keepForm({ caught_at: "2026-06-01T05:59:00.000Z", zone })
      const tap = keep({ zone })
      await sender.wake()

      const [form, bite] = server.calls
      expect(form.body.catch.caught_at_zone).toBe(zone)
      expect(form.body).not.toHaveProperty("caught_at_zone")
      expect(bite.body).toMatchObject({ client_uuid: tap.uuid, caught_at: tap.caught_at, caught_at_zone: zone })

      queue.add({ ...tap, attempted: true, undone: true })
      await sender.wake()
      expect(server.calls[2].method).toBe("DELETE")
      expect(server.calls[2].body).not.toHaveProperty("caught_at_zone")
      expect(server.calls.map(({ url }) => url).join()).not.toContain("America")
    })

    it("asks three times and then waits when the server cannot take it", async () => {
      const item = keepForm()
      server.answer = () => reply(500, "")
      await sender.wake()
      await vi.advanceTimersByTimeAsync(10 * 60_000)
      expect(server.calls).toHaveLength(3)
      expect(queue.list()).toEqual([{ ...item, error: "http_500" }])
    })
  })

  describe("on every signed-in page", () => {
    it("sends waiting items on a page without the bite controller", async () => {
      keep()
      start()
      expect(sender.page).toBeNull()
      document.dispatchEvent(new Event("turbo:load"))
      await settle()
      expect(server.logbook.size).toBe(1)
      expect(queue.list()).toEqual([])
    })

    it("sends when the signal returns and when the page is looked at again, not while it is hidden", async () => {
      start()
      keep()
      window.dispatchEvent(new Event("online"))
      await settle()
      expect(server.calls).toHaveLength(1)

      keep()
      server.next.push(noSignal)
      visibility("visible")
      await settle()
      expect(server.calls).toHaveLength(2)
      visibility("hidden")
      await vi.advanceTimersByTimeAsync(120_000)
      expect(server.calls).toHaveLength(2)
      visibility("visible")
      await settle()
      expect(queue.list()).toEqual([])
    })

    it("starts no timer when a pass ends on a hidden page", async () => {
      vi.spyOn(document, "visibilityState", "get").mockReturnValue("hidden")
      server.next.push(noSignal)
      await sender.take(keep())
      expect(await timersLeft()).toBe(0)
    })

    it("sends no request and starts no timer when this angler has nothing waiting", async () => {
      localStorage.setItem("s2f:catch-queue:70:abc", JSON.stringify({ uuid: "abc", caught_at: START.toISOString() }))
      start()
      document.dispatchEvent(new Event("turbo:load"))
      await settle()
      expect(server.calls).toEqual([])
      expect(await timersLeft()).toBe(0)
    })

    it("sends nothing when nobody is signed in", async () => {
      keep()
      signedIn(null)
      await sender.wake()
      expect(server.calls).toEqual([])
      expect(await timersLeft()).toBe(0)
    })

    it("never raises an error when localStorage cannot be read", async () => {
      vi.stubGlobal("localStorage", undefined)
      await expect(sender.wake()).resolves.toBeUndefined()
      expect(server.calls).toEqual([])
      expect(await timersLeft()).toBe(0)
    })
  })
})
