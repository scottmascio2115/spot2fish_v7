import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import { Queue, currentQueue, fromForm, newItem } from "../../../app/javascript/offline_queue/queue.js"
import { Sender } from "../../../app/javascript/offline_queue/sender.js"
import { ANGLER, KEY, fakeServer, formCatch, noSignal, online, signedIn } from "./support.js"

const START = new Date("2026-06-01T06:00:00.000Z")
const tap = (fishId, name = `Fish ${fishId}`, zone) => newItem({ fishId, fishName: name, spotId: "3", bait: "Worm", zone })

describe("offline queue", () => {
  let queue

  beforeEach(() => {
    vi.useFakeTimers({ now: START })
    localStorage.clear()
    signedIn()
    queue = currentQueue()
  })

  afterEach(() => {
    vi.useRealTimers()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    localStorage.clear()
    document.head.innerHTML = ""
  })

  it("belongs to the angler the page names, and to nobody without one", () => {
    expect(queue.angler).toBe(ANGLER)
    signedIn(null)
    expect(currentQueue()).toBeNull()
  })

  it("stores exactly the agreed fields, one entry per fish", () => {
    const item = tap("11", "Bluegill", "America/Los_Angeles")
    expect(queue.add(item)).toBe(true)
    queue.add(tap("12"))

    expect(localStorage.length).toBe(2)
    expect(JSON.parse(localStorage.getItem(KEY + item.uuid))).toEqual({
      uuid: item.uuid, fish_id: "11", fish_name: "Bluegill", spot_id: "3", bait: "Worm", size: null,
      caught_at: "2026-06-01T06:00:00.000Z", zone: "America/Los_Angeles", share: null, attempted: false, undone: false, error: null,
    })
  })

  it.each([["", "a blank field"], [undefined, "no field"]])("keeps no zone for %j (%s)", (zone) => {
    const item = tap("1", "Bluegill", zone)
    queue.add(item)
    expect(JSON.parse(localStorage.getItem(KEY + item.uuid))).not.toHaveProperty("zone")
  })

  // S2F-231: as phones hold them from before.
  it("an entry without a zone is still listed, sorted and sent", async () => {
    const server = fakeServer()
    const old = (uuid, changes) => {
      const entry = { uuid, fish_id: "1", fish_name: "Bluegill", spot_id: "3", bait: "Worm", size: null, caught_at: "2026-06-01T05:58:00.000Z",
        share: null, attempted: true, undone: false, error: null, ...changes }
      localStorage.setItem(KEY + uuid, JSON.stringify(entry))
      return entry
    }
    const typed = old("b", { caught_at: "2026-06-01T05:59", size: { length: "18", weight: "" }, share: false })
    const tapped = old("a", {})
    const zoned = tap("2", "Walleye", "America/Los_Angeles")
    queue.add(zoned)
    expect(queue.waiting()).toEqual([tapped, typed, zoned])

    await new Sender().wake()
    expect(server.calls.map(({ body }) => body.client_uuid)).toEqual(["a", "b", zoned.uuid])
    expect(server.calls[0].body).not.toHaveProperty("caught_at_zone")
    expect(server.calls[1].body.catch).toMatchObject({ caught_at: "2026-06-01T05:59" })
    expect(server.calls[1].body.catch).not.toHaveProperty("caught_at_zone")
    expect(queue.list()).toEqual([])
  })

  it("names each fish with its own lower-case version 4 UUID", () => {
    const uuids = Array.from({ length: 50 }, () => tap("1").uuid)
    expect(new Set(uuids).size).toBe(50)
    for (const uuid of uuids) expect(uuid).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/)
  })

  it("sends oldest first and keeps the tap time", async () => {
    const server = fakeServer()
    online(false)
    const sender = new Sender()
    const names = []
    for (const fishId of ["3", "1", "2"]) {
      const item = tap(fishId)
      names.push([fishId, item.caught_at])
      queue.add(item)
      sender.take(item)
      vi.advanceTimersByTime(60_000)
    }
    expect(server.calls).toEqual([])

    vi.setSystemTime(new Date("2026-06-01T09:00:00Z"))
    online(true)
    await sender.wake()

    expect(server.calls.map(({ body }) => [body.fish_id, body.caught_at])).toEqual(names)
    expect(names.map(([, time]) => time)).toEqual(
      ["2026-06-01T06:00:00.000Z", "2026-06-01T06:01:00.000Z", "2026-06-01T06:02:00.000Z"])
    expect(queue.list()).toEqual([])
  })

  it("lists only this angler's fish and skips what it cannot read", () => {
    const mine = tap("1")
    queue.add(mine)
    new Queue("70").add(tap("2"))
    localStorage.setItem(`${KEY}broken`, "{")
    localStorage.setItem("theme", "dark")

    expect(queue.list()).toEqual([mine])
  })

  it("tells a form catch, which bite mode's Undo last skips, from a tap by its share choice", () => {
    const [mine, shared] = [formCatch(), formCatch({ share: true })]
    const tapped = tap("1")
    for (const item of [mine, shared, tapped]) queue.add(item)
    expect(queue.waiting().filter((item) => !fromForm(item))).toEqual([tapped])
  })

  it("orders a time typed in the form as UTC, on a phone in Los Angeles too", () => {
    const zone = process.env.TZ
    process.env.TZ = "America/Los_Angeles"
    try {
      expect(new Date().getTimezoneOffset()).not.toBe(0)
      const typed = formCatch({ caught_at: "2026-06-01T05:59" })
      const tapped = tap("1")
      const later = formCatch({ caught_at: "2026-06-01T06:01" })
      for (const item of [later, tapped, typed]) queue.add(item)
      expect(queue.list()).toEqual([typed, tapped, later])
    } finally {
      if (zone === undefined) delete process.env.TZ
      else process.env.TZ = zone
    }
  })

  it("changes and removes one fish, and never brings back one that is gone", () => {
    const item = tap("1")
    queue.add(item)
    queue.update(item.uuid, { attempted: true })
    expect(queue.find(item.uuid)).toEqual({ ...item, attempted: true })

    queue.remove(item.uuid)
    expect(queue.find(item.uuid)).toBeNull()
    queue.update(item.uuid, { error: "too_old" })
    expect(localStorage.length).toBe(0)
  })

  it("deletes an undone fish that was never sent", () => {
    const item = tap("1")
    queue.add(item)
    queue.undo(item.uuid)
    expect(localStorage.length).toBe(0)
    queue.undo(item.uuid)
    expect(localStorage.length).toBe(0)
  })

  it("an attempted item is removed on the server too", async () => {
    const server = fakeServer()
    const sender = new Sender()
    const item = tap("1")
    queue.add(item)
    // The server saves it, the reply is lost.
    server.next.push((call) => { server.answer(call); return noSignal() })
    await sender.take(item)
    expect(server.logbook.has(item.uuid)).toBe(true)

    queue.undo(item.uuid)
    expect(queue.find(item.uuid)).toMatchObject({ undone: true })
    expect(queue.waiting()).toEqual([])
    await sender.wake()

    expect(server.calls.at(-1)).toMatchObject({ url: "/catches/bite/last", method: "DELETE",
      body: { client_uuid: item.uuid, angler_id: ANGLER, spot_id: "3" } })
    expect(server.logbook.size).toBe(0)
    expect(queue.list()).toEqual([])
  })

  it("says so when the phone refuses to store, and reads nothing when it refuses to be read", () => {
    vi.spyOn(Storage.prototype, "setItem").mockImplementation(() => { throw new DOMException("full", "QuotaExceededError") })
    expect(queue.add(tap("1"))).toBe(false)
    vi.restoreAllMocks()

    vi.stubGlobal("localStorage", undefined)
    expect(queue.list()).toEqual([])
    expect(queue.find("x")).toBeNull()
    expect(() => queue.remove("x")).not.toThrow()
  })
})
