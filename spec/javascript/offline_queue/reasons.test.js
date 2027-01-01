import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import { currentQueue, newItem } from "../../../app/javascript/offline_queue/queue.js"
import { Sender } from "../../../app/javascript/offline_queue/sender.js"
import { biteLine, caughtAt, couldNotSend, sortOut } from "../../../app/javascript/offline_queue/reasons.js"
import OfflineWaitingController from "../../../app/javascript/controllers/offline_waiting_controller.js"
import { mount, teardown } from "../test_helper.js"
import { WAITING_HTML, fakeServer, reply, signedIn } from "./support.js"

const START = new Date("2026-06-01T06:00:00.000Z")
const SIGN_IN = "Sign in again to send them."
const RELOAD = "Reload this page to send them. You may need to sign in again."

describe("why a catch has not been sent", () => {
  let queue, sender, server, clock, zone

  const keep = (changes = {}) => {
    vi.setSystemTime(START.getTime() + (clock += 1))
    const item = { ...newItem({ fishId: "1", fishName: "Bluegill", spotId: "3", bait: "Worm" }), ...changes }
    queue.add(item)
    return item
  }
  const refuse = (status, error) => ({ body }) => reply(status, { client_uuid: body.client_uuid, error })
  const plain = (text) => text.replace(/\s/g, " ") // a clock time holds a narrow space

  beforeEach(() => {
    clock = 0
    zone = process.env.TZ
    vi.useFakeTimers({ now: START })
    localStorage.clear()
    signedIn()
    server = fakeServer()
    queue = currentQueue()
    sender = new Sender()
  })

  afterEach(() => {
    teardown()
    if (zone === undefined) delete process.env.TZ
    else process.env.TZ = zone
    vi.useRealTimers()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    localStorage.clear()
    document.head.innerHTML = ""
  })

  describe("a redirect, 401 and stale_token each keep the item with its message", () => {
    it.each([
      ["a redirect", () => ({ ok: false, status: 0, type: "opaqueredirect", text: async () => "" }), SIGN_IN],
      ["a 401, whose error is a sentence", () => reply(401, { error: "You need to sign in or sign up before continuing." }), SIGN_IN],
      ["stale_token", refuse(422, "stale_token"), RELOAD],
      ["other_angler", refuse(409, "other_angler"), "Sign in to your own account to send them."],
      ["suspended", refuse(403, "suspended"), "Your account is under review. We'll try again later."],
    ])("%s", async (_name, answer, message) => {
      server.next.push(answer)
      const { uuid } = keep()
      await sender.wake()

      const { waiting, refused, advice } = sortOut(queue, sender)
      expect(waiting.map((item) => item.uuid)).toEqual([uuid])
      expect(refused).toEqual([])
      expect(advice).toBe(message)
      expect(couldNotSend(waiting[0])).toBeUndefined()

      // Sent once the reason is gone, on the next page load.
      await sender.wake()
      expect(queue.list()).toEqual([])
      expect(server.logbook.size).toBe(1)
    })
  })

  it("suspended is retried on the next load", async () => {
    server.next.push(refuse(403, "suspended"))
    keep()
    await sender.wake()
    await vi.advanceTimersByTimeAsync(10 * 60_000)
    expect(server.calls).toHaveLength(1)

    sender = new Sender()
    await sender.wake()
    expect(server.calls).toHaveLength(2)
    expect(queue.list()).toEqual([])
  })

  it.each([
    ["spot_gone", "Couldn't send: that spot isn't yours any more."],
    ["species_gone", "Couldn't send: that species isn't in the list any more."],
    ["too_old", "Couldn't send: caught more than 7 days ago. Log it by hand, then remove it here."],
    ["invalid", "Couldn't send: the size, bait or time wasn't accepted. Log it by hand, then remove it here."],
  ])("one message per error code: %s, which is not sent again and not counted as waiting", async (code, message) => {
    server.next.push(refuse(422, code))
    const bad = keep()
    keep()
    await sender.wake()
    expect(server.logbook.size).toBe(1)

    const { waiting, refused, advice } = sortOut(queue, sender)
    expect([waiting, advice]).toEqual([[], ""])
    expect(refused.map(couldNotSend)).toEqual([message])

    await sender.wake()
    expect(server.calls).toHaveLength(2)
    expect(queue.find(bad.uuid).error).toBe(code)
  })

  it("a refused fish that is then undone is still taken back on the server", async () => {
    const { uuid } = keep({ attempted: true, undone: true, error: "spot_gone" })
    await sender.wake()
    expect(server.calls.map(({ method, body }) => [method, body.client_uuid])).toEqual([["DELETE", uuid]])
    expect(queue.list()).toEqual([])
  })

  it.each([["none yet", null], ["the server's trouble", "http_500"], ["a code from a newer server", "other_reason"]])(
    "no message for %s: it just waits", (_name, error) => {
      const item = keep({ error })
      expect(sortOut(queue, sender)).toEqual({ waiting: [item], refused: [], advice: "" })
    })

  it("with no signal, what to do about an old answer is not said", async () => {
    keep({ error: "http_401" })
    expect(sortOut(queue, sender).advice).toBe(SIGN_IN)
    server.next.push(() => { throw new TypeError("Failed to fetch") })
    await sender.wake()
    expect(sortOut(queue, sender).advice).toBe("")
  })

  it("nothing waits when nobody is signed in", () => {
    keep()
    signedIn(null)
    expect(sortOut(currentQueue(), sender)).toEqual({ waiting: [], refused: [], advice: "" })
  })

  describe("too_old shows the date and the form link", () => {
    const row = () => document.querySelector("li")

    it("with its species, and only that reason has the link", async () => {
      process.env.TZ = "America/Los_Angeles"
      keep({ fish_name: "Walleye", error: "too_old", caught_at: "2026-05-20T13:05:00.000Z" })
      await mount("offline-waiting", OfflineWaitingController, WAITING_HTML)
      expect(plain(row().textContent)).toContain("Walleye")
      expect(plain(row().textContent)).toContain("May 20, 2026, 6:05 AM")
      expect(row().textContent).toContain("Couldn't send: caught more than 7 days ago. Log it by hand, then remove it here")
      expect(row().querySelector('a[href="/catches/new"]')).not.toBeNull()

      localStorage.clear()
      keep({ error: "invalid" })
      await mount("offline-waiting", OfflineWaitingController, WAITING_HTML)
      expect(row().querySelector("a")).toBeNull()
      expect(row().querySelector("button")).not.toBeNull()
    })
  })

  it("a tap's time is in the phone's time zone, a typed one as it was typed", () => {
    process.env.TZ = "America/Los_Angeles"
    expect(new Date().getTimezoneOffset()).not.toBe(0)
    expect(plain(caughtAt({ caught_at: "2026-06-01T06:00:00.000Z" }))).toBe("May 31, 2026, 11:00 PM")
    expect(plain(caughtAt({ caught_at: "2026-06-01T06:00" }))).toBe("Jun 1, 2026, 6:00 AM")
    // An hour that does not exist in that zone (the clocks go forward).
    expect(plain(caughtAt({ caught_at: "2026-03-08T02:30" }))).toBe("Mar 8, 2026, 2:30 AM")
  })

  // S2F-231: also when the phone is in another zone by then.
  describe("a catch with a zone", () => {
    const shown = (caught_at, zone) => plain(caughtAt({ caught_at, zone }))

    it("shows the time in the catch's own zone", () => {
      process.env.TZ = "America/New_York"
      expect(shown("2026-06-01T06:00:00.000Z", "America/Los_Angeles")).toBe("May 31, 2026, 11:00 PM")
      expect(shown("2026-06-01T06:00:00.000Z")).toBe("Jun 1, 2026, 2:00 AM")
      // Without Z it is as typed, whatever comes with it.
      expect(shown("2026-06-01T06:00", "America/Los_Angeles")).toBe("Jun 1, 2026, 6:00 AM")
    })

    it.each([
      ["2026-11-01T05:30:00.000Z", "Nov 1, 2026, 1:30 AM"],
      ["2026-11-01T06:30:00.000Z", "Nov 1, 2026, 1:30 AM"], // the second one
      ["2026-11-02T04:30:00.000Z", "Nov 1, 2026, 11:30 PM"],
      ["2026-03-08T06:59:00.000Z", "Mar 8, 2026, 1:59 AM"],
      ["2026-03-08T07:00:00.000Z", "Mar 8, 2026, 3:00 AM"],
    ])("both clock changes: %s", (moment, local) => {
      process.env.TZ = "Asia/Tokyo"
      expect(shown(moment, "America/New_York")).toBe(local)
    })

    it("a zone the browser doesn't know falls back to the phone's zone", async () => {
      process.env.TZ = "America/Los_Angeles"
      expect(shown("2026-06-01T06:00:00.000Z", "Mars/Olympus")).toBe("May 31, 2026, 11:00 PM")

      // The card still lists the others, and the catch is sent with its zone.
      vi.stubGlobal("fetch", vi.fn(() => new Promise(() => {})))
      const odd = keep({ zone: "Mars/Olympus" })
      keep({ zone: "America/New_York" })
      keep()
      await mount("offline-waiting", OfflineWaitingController, WAITING_HTML)
      expect([...document.querySelectorAll("[data-slot=time]")].map(({ textContent }) => plain(textContent)))
        .toEqual(["May 31, 2026, 11:00 PM", "Jun 1, 2026, 2:00 AM", "May 31, 2026, 11:00 PM"])
      expect(queue.find(odd.uuid).zone).toBe("Mars/Olympus")
    })
  })

  describe("bite mode's line", () => {
    const fish = (error) => ({ error })
    const line = (waiting, refused = [], advice = "") => biteLine({ waiting: waiting.map(fish), refused: refused.map(fish), advice })

    it.each([
      ["nothing", line([]), ""],
      ["waiting", line([null, null]), "Saved on this phone. 2 waiting for signal."],
      ["waiting for the angler", line([null], [], SIGN_IN), `1 waiting. ${SIGN_IN}`],
      ["one reason", line([], ["spot_gone", "spot_gone"]), "2 couldn't send: that spot isn't yours any more. See your logbook."],
      ["one reason beside waiting", line([null], ["too_old"]), "1 waiting. 1 couldn't send: caught more than 7 days ago. See your logbook."],
      ["two reasons", line([null], ["spot_gone", "invalid"]), "1 waiting. 2 couldn't send: see your logbook."],
      ["something to do first", line([null], ["invalid"], SIGN_IN), `1 waiting. ${SIGN_IN} 1 couldn't send: see your logbook.`],
    ])("%s", (_name, text, expected) => expect(text).toBe(expected))
  })
})
