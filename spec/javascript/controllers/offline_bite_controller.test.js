import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import OfflineBiteController from "../../../app/javascript/controllers/offline_bite_controller.js"
import { currentQueue, newItem } from "../../../app/javascript/offline_queue/queue.js"
import { Sender, sender } from "../../../app/javascript/offline_queue/sender.js"
import { mount, teardown } from "../test_helper.js"
import { ANGLER, KEY, fakeServer, formCatch, inAnotherTab, noSignal, online, reply, signedIn } from "../offline_queue/support.js"

const START = new Date("2026-06-01T06:00:00.000Z")
const HINT = "Keep this page open."
const CANNOT_UNDO = "Can't undo a saved catch without signal. You can delete it from your logbook later."
const waitingFor = (count) => `Saved on this phone. ${count} waiting for signal.`

// The tally as the server draws it, with the bait of the catch it answers and
// the time of the last one.
const tallyHtml = (count, line = "", bait = "Worm", last = START.toISOString()) => `
  <div id="bite_tally"><p>${count} this session</p>
    <form method="post" action="/catches/bite/last"><input type="hidden" name="_method" value="delete">
      <button class="m3-bite-mode__undo" data-saved="${count ? last : ""}"${count ? "" : " disabled"}>Undo last</button>
      <input type="hidden" name="bait" value="${bait}"></form>
    <div class="line">${line}</div></div>`

const species = (id, name) => `
  <form method="post" action="/catches/bite"><button> ${name} </button>
    <input type="hidden" name="fish_id" value="${id}"><input type="hidden" name="bait" value="Worm"></form>`

const page = (count = 0) => `
  <div class="m3-bite-mode" data-controller="offline-bite"
       data-action="submit->offline-bite#submit turbo:fetch-request-error->offline-bite#unanswered"
       data-offline-bite-spot-value="3" data-offline-bite-since-value="${START.getTime() / 1000 - 60}"
       data-offline-bite-bait-value="Worm" data-offline-bite-hint-value="${HINT}">
    <p data-offline-bite-target="status">${HINT}</p>
    ${tallyHtml(count)}
    <div id="species">${species(1, "Bluegill")}${species(2, "Walleye")}</div>
    <form id="other" method="post" action="/catches/bite"><input type="hidden" name="bait" value="Worm">
      <select name="fish_id"><option value="1">Bluegill</option><option value="9" selected>Rare Sturgeon</option></select>
      <button>Log</button></form>
    <form id="bait" method="get" action="/catches/bite"><input name="bait"><button>Use this bait</button></form>
  </div>`

describe("offline_bite_controller", () => {
  let server, element, passedOn

  const $ = (selector) => document.querySelector(selector)
  const status = () => $("[data-offline-bite-target=status]").textContent
  const undoButton = () => $(".m3-bite-mode__undo")
  const tap = (index = 0) => document.querySelectorAll("#species button")[index].click()
  const settle = () => vi.advanceTimersByTimeAsync(0)
  const later = (ms) => vi.advanceTimersByTimeAsync(ms)
  const undo = async () => { undoButton().click(); await later(600) }
  const waiting = () => currentQueue().waiting()
  const close = async () => { element?.remove(); await settle() } // so it lets go of its listeners
  const open = async (count) => { await close(); ({ element } = await mount("offline-bite", OfflineBiteController, page(count))) }

  // Forms the controller leaves alone reach the document, where Turbo listens.
  const listen = (event) => { if (!event.defaultPrevented) passedOn.push(event.target.id || event.target.action); event.preventDefault() }

  beforeEach(async () => {
    vi.useFakeTimers({ now: START })
    localStorage.clear()
    signedIn()
    server = fakeServer()
    const names = { 1: "Bluegill", 2: "Walleye", 9: "Rare Sturgeon" }
    const plain = server.answer
    server.answer = (call) => {
      if (call.method === "GET") return reply(200, `<meta name="angler-id" content="${ANGLER}">${tallyHtml(server.logbook.size)}`)
      const answer = plain(call)
      const removed = call.method === "DELETE"
      return { ...answer, text: async () => JSON.stringify({ ...JSON.parse(await answer.text()),
        tally_html: tallyHtml(server.logbook.size, removed ? "Removed the last catch." : `Logged ${names[call.body.fish_id]}.`, "Old bait") }) }
    }
    passedOn = []
    document.addEventListener("submit", listen)
    await open(0)
  })

  afterEach(async () => {
    await close()
    document.removeEventListener("submit", listen)
    teardown()
    vi.useRealTimers()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    localStorage.clear()
    document.head.innerHTML = ""
  })

  it("keeps a tap, sends it and shows the server's tally with this page's bait", async () => {
    expect(status()).toBe(HINT)
    tap()
    expect(waiting()).toMatchObject([{ fish_id: "1", fish_name: "Bluegill", spot_id: "3", bait: "Worm" }])
    expect(status()).toBe("")
    await settle()

    expect(passedOn).toEqual([])
    expect(server.calls[0].body).toMatchObject({ fish_id: "1", since: String(START.getTime() / 1000 - 60) })
    expect($("#bite_tally").textContent).toContain("Logged Bluegill.")
    expect($("#bite_tally [name=bait]").value).toBe("Worm")
    expect(undoButton().disabled).toBe(false)
    expect(waiting()).toEqual([])
    await later(2_100)
    expect(status()).toBe("")
  })

  // S2F-231: the field catch_zone_controller.js filled in.
  it("keeps and sends the zone of the form that was tapped", async () => {
    for (const selector of ["#species form", "#other"]) {
      $(selector).insertAdjacentHTML("beforeend", '<input type="hidden" name="caught_at_zone" value="America/Los_Angeles">')
      $(`${selector} button`).click()
      expect(waiting()).toMatchObject([{ zone: "America/Los_Angeles" }])
      await settle()
      expect(server.calls.at(-1).body.caught_at_zone).toBe("America/Los_Angeles")
    }
  })

  it("a tap without a zone field stores no zone", async () => {
    tap()
    expect(waiting()).toHaveLength(1)
    expect(waiting()[0]).not.toHaveProperty("zone")
    await settle()
    expect(server.calls[0].body).not.toHaveProperty("caught_at_zone")
  })

  it("logs the species chosen under Other species", async () => {
    $("#other button").click()
    expect(waiting()).toMatchObject([{ fish_id: "9", fish_name: "Rare Sturgeon" }])
    await settle()
    expect(server.logbook.size).toBe(1)
  })

  it("leaves the bait form, and every form when nobody is named, to the page", async () => {
    $("#bait button").click()
    expect(passedOn).toEqual(["bait"])
    signedIn(null)
    window.dispatchEvent(new Event("storage"))
    expect(status()).toBe(HINT)
    tap()
    expect(passedOn).toHaveLength(2)
    expect(server.calls).toEqual([])
    expect(localStorage.length).toBe(0)
  })

  it("ignores the same species within three seconds", async () => {
    tap()
    await later(1_500)
    tap()
    await later(1_499)
    tap()
    expect(server.calls).toHaveLength(1)
    tap(1)
    await settle()
    expect(server.calls).toHaveLength(2)
    await later(1)
    tap()
    await settle()
    expect([...server.logbook.values()].map(({ fish_id }) => fish_id)).toEqual(["1", "2", "1"])
  })

  it("the phone's clock being set back does not swallow taps", async () => {
    tap()
    await later(3_000)
    vi.setSystemTime(START.getTime() - 3_600_000)
    tap()
    await settle()
    expect(server.logbook.size).toBe(2)
  })

  it("says it is waiting as soon as an attempt fails, and clears when it is sent", async () => {
    server.next.push(noSignal)
    tap()
    await settle()
    expect(status()).toBe(waitingFor(1))
    expect(undoButton().disabled).toBe(false)
    await sender.wake()
    expect(status()).toBe("")
  })

  it("says it is waiting after two seconds without an answer, without holding up the next tap", async () => {
    let release
    server.next.push((call) => new Promise((resolve) => { release = () => resolve(server.answer(call)) }))
    tap()
    await later(1_900)
    expect(status()).toBe("")
    await later(200)
    expect(status()).toBe(waitingFor(1))
    tap(1)
    expect(waiting()).toHaveLength(2)
    release()
    await settle()
    expect(server.logbook.size).toBe(2)
    expect(status()).toBe("")
  })

  it("with no signal it counts each tap at once and sends nothing", async () => {
    online(false)
    tap()
    tap(1)
    expect(status()).toBe(waitingFor(2))
    await settle()
    expect(server.calls).toEqual([])
  })

  it("shows fish left from an earlier visit until another tab sends them", async () => {
    server.next.push(noSignal)
    const left = newItem({ fishId: "1", fishName: "Bluegill", spotId: "4", bait: "" })
    currentQueue().add(left)
    await later(5_000)
    await open(0)
    expect(status()).toBe(waitingFor(1))
    // Not of this session, so Undo has nothing to take back.
    expect(undoButton().disabled).toBe(true)

    currentQueue().remove(left.uuid)
    window.dispatchEvent(new Event("storage"))
    expect(status()).toBe(HINT)
  })

  it("after a quick reload it counts every waiting fish once they are two seconds old", async () => {
    online(false)
    tap()
    tap(1)
    await later(500)
    online(true)
    await open(0)
    server.next.push(() => reply(503, "busy"))
    await sender.wake()
    expect(status()).toBe(waitingFor(1)) // the one that met the error
    await later(2_100)
    expect(status()).toBe(waitingFor(2))
  })

  it("says the first tap is waiting after two seconds, however soon another follows", async () => {
    let answer
    server.next.push((call) => new Promise((resolve) => { answer = () => resolve(server.answer(call)) }))
    tap()
    await later(1_900)
    tap(1)
    await later(150)
    const first = status()
    await later(1_900)
    const both = status()
    answer() // before the checks, so the sender is free for the next example
    await settle()
    expect([first, both, status()]).toEqual([waitingFor(1), waitingFor(2), ""])
  })

  it("a page left within two seconds is not drawn again", async () => {
    const draw = vi.spyOn(Object.getPrototypeOf(sender.page), "countsAsWaiting")
    online(false)
    tap()
    tap(1)
    await open(0)
    await close()
    draw.mockClear()
    await later(3_000)
    expect(draw).not.toHaveBeenCalled()
  })

  it("says why a fish could not be sent, or what to do, in the waiting line", async () => {
    const refuse = (status, error) => ({ body }) => reply(status, { client_uuid: body.client_uuid, error })
    server.next.push(refuse(404, "spot_gone"))
    tap(0)
    await settle()
    expect(status()).toBe("1 couldn't send: that spot isn't yours any more. See your logbook.")
    expect($("#bite_tally").textContent).toContain("0 this session")

    server.next.push(() => reply(401, { error: "You need to sign in." }))
    tap(1)
    await settle()
    expect(status()).toBe("1 waiting. Sign in again to send them. 1 couldn't send: see your logbook.")

    online(false)
    window.dispatchEvent(new StorageEvent("storage", { key: null }))
    expect(status()).toBe("1 waiting. 1 couldn't send: that spot isn't yours any more. See your logbook.")
  })

  it("does not show the tally of a fish from another spot", async () => {
    currentQueue().add(newItem({ fishId: "1", fishName: "Bluegill", spotId: "4", bait: "" }))
    await sender.wake()
    expect(server.logbook.size).toBe(1)
    expect($("#bite_tally").textContent).toContain("0 this session")
  })

  it("keeps the tally it has when an answer brings none", async () => {
    server.next.push(({ body }) => reply(200, { client_uuid: body.client_uuid, result: "saved" }))
    tap()
    await settle()
    expect($("#bite_tally").textContent).toContain("0 this session")
    // The fish is saved, so it can be undone.
    expect(undoButton().disabled).toBe(false)
  })

  it("carries on when the flag goes off under an open page", async () => {
    const answers = (tally) => ({ body }) => reply(200, { client_uuid: body.client_uuid, result: body.fish_id ? "saved" : "removed", tally_html: tally })
    server.next.push(answers('<div id="bite_tally">1 Bluegill<form><button class="m3-bite-mode__undo">Undo last</button></form></div>'),
      answers('<div id="bite_tally">No fish yet</div>'))
    tap()
    await settle()
    expect(undoButton().disabled).toBe(false)
    undoButton().click()
    await later(600)
    expect($("#bite_tally").textContent).toBe("No fish yet")
    tap(1)
    await settle()
    expect(server.logbook.size).toBe(1)
    expect(waiting()).toEqual([])
  })

  it("stops telling a page that is gone", async () => {
    expect(sender.page).not.toBeNull()
    element.remove()
    await settle()
    expect(sender.page).toBeNull()
  })

  it("a page that replaced this one keeps the sender's attention", async () => {
    const next = { confirmed() {}, changed() {} }
    sender.page = next
    element.remove()
    await settle()
    expect(sender.page).toBe(next)
    sender.page = null
  })

  it("two taps are a double tap only when both clocks say so", async () => {
    // Asleep, a phone may stop the page's own clock; the wall clock goes on.
    vi.spyOn(performance, "now").mockReturnValue(1_000)
    tap()
    await later(2_999)
    tap()
    expect(waiting().length + server.logbook.size).toBe(1)
    await later(1)
    tap()
    await settle()
    expect(server.logbook.size).toBe(2)
  })

  describe("another tab", () => {
    const otherTabSends = async () => {
      await inAnotherTab(() => new Sender().wake())
      await later(300)
    }
    const tapUnsent = async (index = 0) => {
      online(false)
      tap(index)
      await later(10)
      online(true)
    }
    const removed = () => server.calls.filter(({ method }) => method === "DELETE").map(({ body }) => body.client_uuid)
    const read = () => server.calls.filter(({ method }) => method === "GET")
    const logbook = () => [...server.logbook.values()].map(({ fish_id }) => fish_id)

    it("sent the newest fish: Undo takes that one back, not the one saved here", async () => {
      tap()
      await later(10)
      await tapUnsent(1)
      const [{ uuid }] = waiting()
      await otherTabSends()
      expect(status()).toBe("")
      expect(logbook()).toEqual(["1", "2"])
      await undo()
      expect(removed()).toEqual([uuid])
      expect(logbook()).toEqual(["1"])
      await undo()
      expect(logbook()).toEqual([])
    })

    it("sent the first fish: the tally catches up without a tap and Undo is there", async () => {
      await tapUnsent()
      await otherTabSends()
      expect(status()).toBe("")
      expect($("#bite_tally").textContent).toContain("1 this session")
      expect(undoButton().disabled).toBe(false)
      expect(read()[0].url).toBe(`/catches/bite?spot_id=3&since=${START.getTime() / 1000 - 60}&bait=Worm`)
      expect(server.calls.filter(({ method }) => method === "POST")).toHaveLength(1)
      await undo()
      expect(logbook()).toEqual([])
    })

    it("sent an older fish: Undo still goes by the order of the taps", async () => {
      server.next.push(({ body }) => reply(422, { client_uuid: body.client_uuid, error: "suspended" }))
      tap()
      await later(10)
      tap(1)
      await settle()
      await otherTabSends()
      expect(logbook()).toEqual(["2", "1"])
      await undo()
      expect(logbook()).toEqual(["1"])
    })

    it("undid a waiting fish: it is not counted as saved, nor sent again", async () => {
      tap()
      await later(10)
      server.next.push((call) => { server.answer(call); return noSignal() })
      tap(1)
      await settle()
      const [{ uuid }] = waiting()
      await inAnotherTab(() => currentQueue().undo(uuid))
      await otherTabSends()
      expect(localStorage.length).toBe(0)
      expect($("#bite_tally").textContent).toContain("1 this session")
      const posts = server.calls.filter(({ method }) => method === "POST").length
      await undo()
      expect(logbook()).toEqual([])
      expect(removed()).toEqual([uuid, server.calls[0].body.client_uuid])
      expect(server.calls.filter(({ method }) => method === "POST")).toHaveLength(posts)
    })

    it("deleted a fish never sent, or removed a refused one: neither was saved", async () => {
      await tapUnsent()
      await inAnotherTab(() => currentQueue().undo(waiting()[0].uuid))
      await settle()
      expect(undoButton().disabled).toBe(true)
      expect(read()).toEqual([])

      server.next.push(({ body }) => reply(404, { client_uuid: body.client_uuid, error: "spot_gone" }))
      tap(1)
      await settle()
      await inAnotherTab(() => currentQueue().remove(waiting()[0].uuid))
      await settle()
      expect(undoButton().disabled).toBe(true)
    })

    it("sent another angler's fish, or one of another spot: nothing changes here", async () => {
      const elsewhere = newItem({ fishId: "1", fishName: "Bluegill", spotId: "4", bait: "" })
      const sent = JSON.stringify({ ...newItem({ fishId: "1", fishName: "Bluegill", spotId: "3", bait: "" }), attempted: true })
      currentQueue().add(elsewhere)
      await otherTabSends()
      window.dispatchEvent(new StorageEvent("storage", { key: `s2f:catch-queue:8:${elsewhere.uuid}`, oldValue: sent, newValue: null }))
      window.dispatchEvent(new StorageEvent("storage", { key: `${KEY}x`, oldValue: "junk", newValue: null }))
      await settle()
      expect(read()).toEqual([])
      expect(undoButton().disabled).toBe(true)
    })

    it("sent several: the tally is read again once, not once per fish", async () => {
      await tapUnsent()
      await tapUnsent(1)
      await otherTabSends()
      expect(read()).toHaveLength(1)
      expect($("#bite_tally").textContent).toContain("2 this session")
    })

    it("a tally read before this page's own tap was saved never replaces the newer one", async () => {
      await tapUnsent()
      const answer = server.answer
      let release
      server.answer = (call) => (call.method === "GET" && !release
        ? new Promise((resolve) => { const old = answer(call); release = () => resolve(old) }) : answer(call))
      await otherTabSends()
      tap(1)
      await settle()
      expect($("#bite_tally").textContent).toContain("2 this session")
      release()
      await later(300)
      expect($("#bite_tally").textContent).toContain("2 this session")
      expect(read()).toHaveLength(2)
    })

    it("keeps the tally it has when the page read is not this angler's bite page", async () => {
      const answer = server.answer
      const pages = [reply(200, "<h1>Sign in</h1>"), reply(200, `<meta name="angler-id" content="8">${tallyHtml(9)}`)]
      server.answer = (call) => (call.method === "GET" ? pages.shift() : answer(call))
      await tapUnsent()
      await otherTabSends()
      await tapUnsent(1)
      await otherTabSends()
      expect(pages).toEqual([])
      expect($("#bite_tally").textContent).toContain("0 this session")
      await later(60_000)
      expect(read()).toHaveLength(2)
    })

    it("asks for the tally again when there was no signal for it, until the page is gone", async () => {
      const answer = server.answer
      let signal = false
      server.answer = (call) => (call.method === "GET" && !signal ? noSignal() : answer(call))
      await tapUnsent()
      await otherTabSends()
      expect($("#bite_tally").textContent).toContain("0 this session")
      expect(undoButton().disabled).toBe(false)
      signal = true
      await later(30_000)
      expect($("#bite_tally").textContent).toContain("1 this session")

      signal = false
      await tapUnsent(1)
      await otherTabSends()
      const before = read().length
      element.remove()
      await later(60_000)
      expect(read()).toHaveLength(before)
    })

    it("a read that fails after the page is gone is not tried again", async () => {
      const answer = server.answer
      let fail
      server.answer = (call) => (call.method === "GET"
        ? new Promise((_resolve, reject) => { fail = () => reject(new TypeError("Failed to fetch")) }) : answer(call))
      await tapUnsent()
      await otherTabSends()
      element.remove()
      fail()
      await later(60_000)
      expect(read()).toHaveLength(1)
    })
  })

  describe("a phone that refuses to store", () => {
    beforeEach(() => {
      vi.spyOn(Storage.prototype, "setItem").mockImplementation(() => { throw new Error("full") })
    })

    it("still sends the tap, and can undo it", async () => {
      tap()
      await settle()
      expect(server.logbook.size).toBe(1)
      expect($("#bite_tally").textContent).toContain("Logged Bluegill.")
      expect(status()).toBe("")
      await undo()
      expect(server.logbook.size).toBe(0)
    })

    it("says it is not saved when that fails too, and takes the next tap at once", async () => {
      server.next.push(noSignal)
      tap()
      await settle()
      expect(status()).toBe("Not saved. Try again when you have signal.")
      tap()
      await settle()
      expect(server.logbook.size).toBe(1)
      expect(status()).toBe("")
    })
  })

  describe("Undo last", () => {
    it("deletes a fish that was never sent, and lets the species be tapped again", async () => {
      online(false)
      tap()
      await undo()
      expect(localStorage.length).toBe(0)
      expect(status()).toBe("Removed the last catch.")
      expect(undoButton().disabled).toBe(true)
      expect(passedOn).toEqual([])
      tap()
      expect(waiting()).toHaveLength(1)
    })

    // S2F-203. The server's undo by UUID only removes bite-mode catches.
    it("skips a form catch, waiting or saved, on a phone in Los Angeles too", async () => {
      const zone = process.env.TZ
      process.env.TZ = "America/Los_Angeles"
      try {
        expect(new Date().getTimezoneOffset()).not.toBe(0)
        const kept = formCatch()
        currentQueue().add(kept)
        await open(0)
        expect(status()).toBe(waitingFor(1)) // it waits, whatever its time
        online(false)
        expect(undoButton().disabled).toBe(true)

        tap()
        await undo()
        expect(waiting()).toEqual([kept])
        expect(undoButton().disabled).toBe(true)

        online(true)
        server.next.push(({ url, body }) => reply(url === "/catches" ? 200 : 404, { client_uuid: body.client_uuid, result: "saved" }))
        await sender.wake()
        expect(waiting()).toEqual([])
        expect(undoButton().disabled).toBe(true)
      } finally {
        if (zone === undefined) delete process.env.TZ
        else process.env.TZ = zone
      }
    })

    it("takes back a sent but unconfirmed fish on the server", async () => {
      server.next.push((call) => { server.answer(call); return noSignal() })
      tap()
      await settle()
      expect(server.logbook.size).toBe(1)
      await undo()
      expect(server.logbook.size).toBe(0)
      expect(localStorage.length).toBe(0)
      expect($("#bite_tally").textContent).toContain("Removed the last catch.")
    })

    it("takes the newest first, waiting or saved", async () => {
      // The older fish is refused and stays; the newer one is saved.
      server.next.push(({ body }) => reply(422, { client_uuid: body.client_uuid, error: "invalid" }))
      tap()
      await later(10)
      tap(1)
      await settle()
      expect(server.logbook.size).toBe(1)
      await undo()
      expect(server.logbook.size).toBe(0)
      expect(waiting()).toHaveLength(1)
      await undo()
      expect(waiting()).toEqual([])
    })

    it("takes back a saved fish by its uuid, one per press", async () => {
      tap()
      await later(10)
      tap(1)
      await settle()
      undoButton().click()
      expect(undoButton().disabled).toBe(true)
      undoButton().click()
      await settle()
      expect(server.calls.filter(({ method }) => method === "DELETE").map(({ body }) => body.client_uuid))
        .toEqual([server.calls[1].body.client_uuid])
      expect([...server.logbook.values()].map(({ fish_id }) => fish_id)).toEqual(["1"])
      expect(passedOn).toEqual([])
    })

    it("without signal, a saved fish stays and the page says why", async () => {
      tap()
      await settle()
      online(false)
      await undo()
      expect(status()).toBe(CANNOT_UNDO)
      expect(server.logbook.size).toBe(1)
      expect(passedOn).toEqual([])

      online(true)
      server.next.push(noSignal)
      await undo()
      expect(status()).toBe(CANNOT_UNDO)
      // Asked again by the same uuid, so a lost reply never costs a second fish.
      await undo()
      expect(server.logbook.size).toBe(0)
      expect(status()).toBe("")
    })

    it("a fish from before the page was reloaded goes through today's undo", async () => {
      await open(2)
      expect(undoButton().disabled).toBe(false)
      undoButton().click()
      expect(passedOn).toEqual([expect.stringContaining("/catches/bite/last")])

      const failed = (target) => target.dispatchEvent(new CustomEvent("turbo:fetch-request-error", { bubbles: true }))
      failed($("#bait"))
      expect(status()).toBe(HINT)
      failed(undoButton().form)
      expect(status()).toBe(CANNOT_UNDO)
    })

    it("counts a waiting fish of this session after a reload", async () => {
      online(false)
      tap()
      await open(0)
      expect(undoButton().disabled).toBe(false)
      await undo()
      expect(localStorage.length).toBe(0)
    })

    it("after a reload, a refused fish does not go before a newer saved one", async () => {
      server.next.push(({ body }) => reply(422, { client_uuid: body.client_uuid, error: "invalid" }))
      tap()
      await settle()
      const saved = new Date(START.getTime() + 5_000).toISOString()
      await open(1)
      undoButton().dataset.saved = saved
      await undo()
      expect(passedOn).toEqual([expect.stringContaining("/catches/bite/last")])
      expect(waiting()).toHaveLength(1)

      online(false)
      await undo()
      expect(status()).toBe(CANNOT_UNDO)
      expect(waiting()).toHaveLength(1)

      // Once that one is gone, the refused fish is the newest.
      undoButton().dataset.saved = ""
      await undo()
      expect(waiting()).toEqual([])
    })

    it("stays there for a waiting fish when today's undo swaps the tally", async () => {
      online(false)
      tap()
      await later(3_000)
      $("#bite_tally").outerHTML = tallyHtml(0, "Removed the last catch.")
      await settle()
      expect(undoButton().disabled).toBe(false)
    })
  })
})
