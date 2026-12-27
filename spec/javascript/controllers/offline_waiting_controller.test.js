import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import OfflineWaitingController from "../../../app/javascript/controllers/offline_waiting_controller.js"
import DismissibleController from "../../../app/javascript/controllers/dismissible_controller.js"
import { currentQueue, newItem } from "../../../app/javascript/offline_queue/queue.js"
import { sender } from "../../../app/javascript/offline_queue/sender.js"
import { mount, teardown } from "../test_helper.js"
import { WAITING_HTML, fakeServer, inAnotherTab, noSignal, reply, signedIn } from "../offline_queue/support.js"

const START = new Date("2026-06-01T06:00:00.000Z")
const HINT = "They're sent when you have signal."

describe("offline_waiting_controller", () => {
  let server, element, clock

  const $ = (selector) => document.querySelector(selector)
  const title = () => $("[data-offline-waiting-target=title]").textContent
  const advice = () => $("[data-offline-waiting-target=advice]").textContent
  const rows = () => [...document.querySelectorAll("li")]
  const settle = () => vi.advanceTimersByTimeAsync(0)
  const keep = (name = "Bluegill", changes = {}) => {
    vi.setSystemTime(START.getTime() + (clock += 1))
    const item = { ...newItem({ fishId: "1", fishName: name, spotId: "3", bait: "Worm" }), ...changes }
    currentQueue().add(item)
    return item
  }
  const open = async () => {
    const page = await mount("offline-waiting", OfflineWaitingController, `${WAITING_HTML}<div id="catches"></div>`)
    page.app.register("dismissible", DismissibleController)
    element = page.element
    await settle()
  }

  beforeEach(() => {
    clock = 0
    vi.useFakeTimers({ now: START })
    localStorage.clear()
    signedIn()
    server = fakeServer()
  })

  afterEach(async () => {
    element?.remove()
    await settle()
    teardown()
    sender.noSignal = false
    vi.clearAllTimers()
    vi.useRealTimers()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    localStorage.clear()
    document.head.innerHTML = ""
  })

  it("renders nothing when empty", async () => {
    await open()
    expect(element.hidden).toBe(true)
    expect(rows()).toEqual([])
    expect(title()).toBe("")

    // Nor for another angler's, or for one taken back.
    signedIn("8")
    keep()
    signedIn()
    keep("Walleye", { attempted: true, undone: true })
    await open()
    expect(element.hidden).toBe(true)
    signedIn(null)
    await open()
    expect(element.hidden).toBe(true)
  })

  it("lists each waiting catch with its count, species and time, until it is sent", async () => {
    keep()
    keep("<b>Walleye</b>")
    await open()
    expect(element.hidden).toBe(false)
    expect(title()).toBe("2 catches waiting")
    expect(advice()).toBe(HINT)
    expect(rows().map((row) => row.querySelector("strong").textContent)).toEqual(["Bluegill", "<b>Walleye</b>"])
    expect(rows()[0].textContent).toMatch(/2026/)
    expect($("li button, li a")).toBeNull()

    server.next.push(server.answer, noSignal)
    await sender.wake()
    expect(title()).toBe("1 catch waiting. 1 sent")
    expect(rows()).toHaveLength(1)

    await sender.wake()
    expect(title()).toBe("2 sent")
    expect(advice()).toBe("Refresh to see your logbook.")
    expect(rows()).toEqual([])
    expect(element.hidden).toBe(false)
  })

  // Saved, its reply lost, then deleted from the logbook in another place: the
  // server says already_saved, and the phone cannot know it is gone (S2F-205).
  it("does not promise that a catch the server already had is in the logbook", async () => {
    keep("Bluegill", { attempted: true, error: "http_500" })
    await open()
    server.next.push(({ body }) => reply(200, { client_uuid: body.client_uuid, result: "already_saved" }))
    await sender.wake()
    expect(title()).toBe("1 sent")
    expect(advice()).toBe("Refresh to see your logbook.")
    expect(currentQueue().list()).toEqual([])
  })

  it("one taken back on the server is not one sent", async () => {
    keep("Bluegill", { attempted: true, undone: true })
    await open()
    await sender.wake()
    expect(element.hidden).toBe(true)
  })

  it("says what to do when the session has expired", async () => {
    keep()
    await open()
    server.next.push(() => reply(401, { error: "You need to sign in <b>now</b>." }))
    await sender.wake()
    expect(title()).toBe("1 catch waiting")
    expect(advice()).toBe("Sign in again to send them.")
  })

  it("counts what another tab sent, and not what it refused, undid or cleared", async () => {
    const [sent, undone, refused, cleared] = ["A", "B", "C", "D"].map((name) => keep(name))
    const never = keep("E")
    await open()
    await inAnotherTab(() => {
      const queue = currentQueue()
      for (const { uuid } of [sent, undone, refused, cleared]) queue.update(uuid, { attempted: true })
      queue.remove(sent.uuid)
      queue.update(undone.uuid, { undone: true })
      queue.remove(undone.uuid)
      queue.update(refused.uuid, { error: "spot_gone" })
      queue.update(cleared.uuid, { error: "http_500" })
      queue.remove(cleared.uuid)
      queue.remove(never.uuid)
    })
    expect(title()).toBe("1 couldn't send. 1 sent")
    expect(advice()).toBe("Refresh to see your logbook.")
    expect(rows()).toHaveLength(1)
  })

  describe("Remove", () => {
    const remove = (index = 0) => rows()[index].querySelector("button").click()

    beforeEach(async () => {
      keep("Bluegill", { attempted: true, error: "spot_gone" })
      keep("Walleye", { attempted: true, error: "invalid" })
      await open()
    })

    it("asks first, then deletes that one from the phone with its error still set", async () => {
      const left = []
      const note = ({ oldValue, newValue }) => { if (newValue === null) left.push(JSON.parse(oldValue)) }
      window.addEventListener("storage", note)
      const confirm = vi.spyOn(window, "confirm").mockReturnValue(false)
      expect(title()).toBe("2 couldn't send")
      expect(advice()).toBe("")
      remove()
      expect(confirm).toHaveBeenCalledWith("Remove this catch from this phone? It isn't in your logbook.")
      expect(currentQueue().list()).toHaveLength(2)

      confirm.mockReturnValue(true)
      await inAnotherTab(() => remove())
      window.removeEventListener("storage", note)
      expect(rows().map((row) => row.querySelector("strong").textContent)).toEqual(["Walleye"])
      expect(left).toMatchObject([{ fish_name: "Bluegill", error: "spot_gone" }])
      expect(document.activeElement).toBe($("[data-offline-waiting-target=title]"))
      expect(server.calls).toEqual([])
    })

    it("after the last one the card goes and the focus is on the logbook", async () => {
      vi.spyOn(window, "confirm").mockReturnValue(true)
      remove()
      await settle()
      remove()
      expect($("[data-controller~=offline-waiting]")).toBeNull()
      expect(document.activeElement.id).toBe("catches")
      expect(currentQueue().list()).toEqual([])
    })
  })

  it("a redraw with nothing new leaves the buttons alone, so the focus stays", async () => {
    keep("Bluegill", { error: "spot_gone" })
    await open()
    const button = $("li button")
    button.focus()
    await sender.page.changed()
    expect($("li button")).toBe(button)
    expect(document.activeElement).toBe(button)
  })

  it("lets go of the sender when the page is left, unless another page took over", async () => {
    await open()
    expect(sender.page).not.toBeNull()
    element.remove()
    await settle()
    expect(sender.page).toBeNull()

    await open()
    const next = { changed: vi.fn(), confirmed: vi.fn() }
    sender.page = next
    element.remove()
    await settle()
    expect(sender.page).toBe(next)
    sender.page = null
  })
})
