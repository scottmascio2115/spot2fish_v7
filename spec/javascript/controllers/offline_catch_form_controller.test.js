import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import * as Turbo from "@hotwired/turbo"
import CatchPrefillController from "../../../app/javascript/controllers/catch_prefill_controller.js"
import ComboboxController from "../../../app/javascript/controllers/combobox_controller.js"
import FilePreviewController from "../../../app/javascript/controllers/file_preview_controller.js"
import OfflineCatchFormController from "../../../app/javascript/controllers/offline_catch_form_controller.js"
import { currentQueue } from "../../../app/javascript/offline_queue/queue.js"
import { sender } from "../../../app/javascript/offline_queue/sender.js"
import { flush, mount, teardown } from "../test_helper.js"
import { KEY, fakeServer, noSignal, online, reply, signedIn } from "../offline_queue/support.js"

// S2F-203. The form goes through the real Turbo, so what it does with a lost
// request, a stopped one and an answer is Turbo's own, not a copy of it. Only
// fetch is replaced: a page submit is answered by `next`, the sender's JSON by
// the fake server.
const NOW = new Date("2026-06-01T06:00:20.000Z")
const OPENED = "2026-06-01T06:00" // "When?" as the server fills it in: UTC, no zone
const SAVED = "Saved on this phone. It will be sent when you have signal."
const NOT_SAVED = "Not saved yet. Keep this page open and tap Save again when you have signal."
const EDITED = "Saved on this phone as it was when you tapped Save. What you changed since is still here: Save logs it as another catch."
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/

// catches/_form.html.erb with native fields. The parts the controller needs
// are checked on the real one in spec/requests/offline_catch_queue_spec.rb.
const FORM = "[data-controller~=offline-catch-form]"
const page = ({ prefill = true, zone = null, opened = OPENED } = {}) => `
  <div id="spinner"></div><div id="flash"></div>
  <div id="new_catch"><form method="post" action="/catches" enctype="multipart/form-data"
      data-controller="file-preview offline-catch-form${prefill ? " catch-prefill" : ""}"
      data-action="turbo:submit-start->file-preview#submitStart turbo:submit-end->file-preview#submitEnd
        turbo:submit-start->offline-catch-form#start turbo:submit-end->offline-catch-form#end pageshow@window->offline-catch-form#shown
        submit->offline-catch-form#submit"
      data-offline-catch-form-combobox-outlet="${FORM} .m3-combobox" data-offline-catch-form-catch-prefill-outlet="${FORM}"
      data-catch-prefill-baits-value='{"3":"Worm","4":"Frog"}' data-catch-prefill-bait-value="${prefill ? "Worm" : ""}">
    <input type="hidden" name="client_uuid" data-offline-catch-form-target="uuid">
    ${prefill ? '<input type="hidden" name="from" value="spot_patterns"><input type="hidden" name="prefill[spot_id]" value="3"><input type="hidden" name="prefill[bait]" value="Worm">' : ""}
    <select label="x" name="catch[spot_id]" data-action="change->catch-prefill#spotChanged">
      <option value="">No spot</option><option value="3" selected>Secret Cove</option><option value="4">Dry Creek</option></select>
    <div class="m3-combobox" data-controller="combobox">
      <input type="hidden" name="catch[fish_id]" data-combobox-target="value">
      <input label="x" id="species" data-combobox-target="input" data-action="input->combobox#filter">
      <ul data-combobox-target="list" hidden>
        <li role="option" data-value="1" data-label="Bluegill" data-action="click->combobox#select">Bluegill</li>
        <li role="option" data-value="2" data-label="Walleye" data-action="click->combobox#select">Walleye</li></ul></div>
    ${prefill ? `<p data-catch-prefill-target="note"><span data-catch-prefill-target="spotNote">Spot from your last catch: Secret Cove.</span>
      <span data-catch-prefill-target="baitNote">Bait from your last catch there: Worm.</span></p>` : ""}
    <input label="x" type="datetime-local" name="catch[caught_at]" value="${opened}">
    ${zone === null ? "" : `<input type="hidden" name="catch[caught_at_zone]" value="${zone}">`}
    <input label="x" name="catch[weight]"><input label="x" name="catch[length]">
    <input label="x" name="catch[bait_used]" ${prefill ? 'value="Worm" data-catch-prefill-target="bait"' : ""}>
    <input label="x" name="catch[weather_conditions]"><textarea label="x" name="catch[notes]"></textarea>
    <input type="file" name="catch[photo]" data-file-preview-target="input">
    <input type="hidden" name="catch[public]" value="0"><input type="checkbox" name="catch[public]" value="1">
    <p role="status" data-offline-catch-form-target="status" data-saved="${SAVED}" data-not-saved="${NOT_SAVED}" data-edited="${EDITED}"></p>
    <button type="submit" data-file-preview-target="submit">Save catch</button>
  </form></div>`

describe("offline_catch_form_controller", () => {
  let server, next, posts, zone

  const $ = (selector) => document.querySelector(selector)
  const form = () => $("form")
  const field = (name) => [...document.getElementsByName(`catch[${name}]`)].pop()
  const status = () => $("[role=status]").textContent
  const uuid = () => $("[name=client_uuid]").value
  const save = () => $("button[type=submit]")
  const waiting = () => currentQueue().waiting()
  const later = (ms) => vi.advanceTimersByTimeAsync(ms)
  const settle = () => later(20) // Turbo draws an answer in the next frame

  async function open(options) {
    const { app } = await mount("offline-catch-form", OfflineCatchFormController, page(options))
    app.register("combobox", ComboboxController)
    app.register("catch-prefill", CatchPrefillController)
    app.register("file-preview", FilePreviewController)
    await flush()
  }

  const pick = (name) => [...document.querySelectorAll("[role=option]")].find(({ textContent }) => textContent === name).click()
  function fill(values = {}) {
    pick("Bluegill")
    for (const [name, value] of Object.entries({ weight: "3.5", length: "18", bait_used: "Senko", ...values })) field(name).value = value
  }
  const type = (name, value) => {
    field(name).value = value
    field(name).dispatchEvent(new Event("input", { bubbles: true }))
  }
  const photo = () => Object.defineProperty(field("photo"), "files",
    { configurable: true, value: [new File(["x"], "fish.png", { type: "image/png" })] })
  // jsdom reads the picked file from its own list, not from `files`.
  function withPhoto() {
    photo()
    const native = window.FormData
    vi.stubGlobal("FormData", class extends native {
      constructor(...args) {
        super(...args)
        if (args[0]) this.set("catch[photo]", field("photo").files[0])
      }
    })
  }

  async function tapSave(...answers) {
    next.push(...answers)
    save().click()
    await settle()
  }

  const stream = (html, status = 200) => () => new Response(html, { status, headers: { "Content-Type": "text/vnd.turbo-stream.html" } })
  const logged = stream('<turbo-stream action="update" target="new_catch"><template></template></turbo-stream>')
  const kept = stream('<turbo-stream action="update" target="flash"><template>Logged.</template></turbo-stream>') // the form stays
  const refused = stream('<turbo-stream action="update" target="flash"><template>No.</template></turbo-stream>', 500)
  const hangs = ({ signal }) => new Promise((_resolve, reject) => signal.addEventListener("abort", () => reject(signal.reason)))
  // The answer arrives, and then the signal goes before its text does.
  const cutOff = () => new Response(new ReadableStream({ pull: (body) => body.error(new TypeError("network error")) }),
    { status: 200, headers: { "Content-Type": "text/vnd.turbo-stream.html" } })

  // Turbo throws what fetch threw once it has told the page.
  const unhandled = (error) => { if (!(error instanceof TypeError) && error?.name !== "AbortError") throw error }

  beforeEach(async () => {
    zone = process.env.TZ
    process.on("unhandledRejection", unhandled)
    vi.spyOn(console, "error").mockImplementation(() => {})
    vi.useFakeTimers({ now: NOW })
    localStorage.clear()
    signedIn()
    online(true)
    server = fakeServer()
    next = []
    posts = []
    const json = server.fetch
    const fetch = vi.fn(async (url, options) => {
      if (typeof options?.body === "string") return json(url, options)
      posts.push(Object.fromEntries(options.body))
      return next.shift()(options)
    })
    vi.stubGlobal("fetch", fetch)
    window.fetch = fetch
    Turbo.start()
    await open()
  })

  afterEach(async () => {
    $("form")?.remove()
    await settle()
    clearTimeout(vi.getTimerCount())
    process.env.TZ = zone
    if (zone === undefined) delete process.env.TZ
    teardown()
    vi.useRealTimers()
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    localStorage.clear()
    document.head.innerHTML = ""
    await new Promise((resolve) => setTimeout(resolve))
    process.off("unhandledRejection", unhandled)
  })

  // What a lost save left behind, before the sender had an answer.
  const noAnswer = () => { server.next.push(noSignal) }

  it("with signal, sends the uuid with the first attempt and says nothing", async () => {
    fill()
    const sent = uuid()
    expect(sent).toMatch(UUID)
    await tapSave(logged)
    expect(posts).toHaveLength(1)
    expect(posts[0]).toMatchObject({ client_uuid: sent, "catch[fish_id]": "1", "catch[public]": "0" })
    expect(posts[0]).not.toHaveProperty("late")
    expect(localStorage).toHaveLength(0)
    expect(server.calls).toEqual([])
    expect(form()).toBeNull()
  })

  it("stores only the allowed fields", async () => {
    fill()
    field("public").checked = true
    const sent = uuid()
    noAnswer()
    await tapSave(noSignal)

    expect(localStorage).toHaveLength(1)
    expect(JSON.parse(localStorage.getItem(KEY + sent))).toEqual({
      uuid: sent, fish_id: "1", fish_name: "Bluegill", spot_id: "3", bait: "Senko", size: { length: "18", weight: "3.5" },
      caught_at: OPENED, share: true, attempted: true, undone: false, error: null,
    })
    expect(status()).toBe(SAVED)
  })

  it("stores an unticked share choice as false, and no spot, size or bait as none", async () => {
    fill({ spot_id: "", weight: "", length: "", bait_used: "" })
    noAnswer()
    await tapSave(noSignal)
    expect(waiting()).toMatchObject([{ share: false, spot_id: "", bait: "", size: { length: "", weight: "" } }])
  })

  it("names the species from the list, whatever was typed over it since", async () => {
    fill()
    $("#species").value = "1 sent"
    noAnswer()
    await tapSave(noSignal)
    expect(waiting()[0].fish_name).toBe("Bluegill")
  })

  it("sends what it stored at once when there is signal after all", async () => {
    fill()
    const sent = uuid()
    await tapSave(noSignal)
    expect(server.calls).toMatchObject([{ url: "/catches", body: { client_uuid: sent, late: 1 } }])
    expect(waiting()).toEqual([])
  })

  it("clears the form once it is stored: species, size, bait and the share choice", async () => {
    fill()
    field("public").checked = true
    vi.setSystemTime(new Date("2026-06-01T09:41:59Z"))
    noAnswer()
    await tapSave(noSignal)

    for (const name of ["fish_id", "weight", "length", "bait_used"]) expect(field(name).value).toBe("")
    expect($("#species").value).toBe("")
    expect($("[aria-selected=true]")).toBeNull()
    expect(field("public").checked).toBe(false)
    expect(field("spot_id").value).toBe("3")
    expect(field("caught_at").value).toBe("2026-06-01T09:41")
    expect($("[name=from], [name^=prefill]")).toBeNull()
    expect(save().disabled).toBe(false)
    expect(save().textContent).toBe("Save catch")
  })

  it("keeps the bait of the spot working after the clear", async () => {
    fill()
    noAnswer()
    await tapSave(noSignal)
    expect($("[data-catch-prefill-target=note]").hidden).toBe(true)

    field("spot_id").value = "4"
    field("spot_id").dispatchEvent(new Event("change", { bubbles: true }))
    expect(field("bait_used").value).toBe("Frog")
    expect($("[data-catch-prefill-target=note]").hidden).toBe(false)
    expect($("[data-catch-prefill-target=spotNote]").hidden).toBe(true)
  })

  it("clears a form without the prefill too", async () => {
    await open({ prefill: false })
    fill()
    noAnswer()
    await tapSave(noSignal)
    expect(field("bait_used").value).toBe("")
    expect(status()).toBe(SAVED)
  })

  it("hides the page's spinner, which Turbo leaves turning when no answer comes", async () => {
    $("#spinner").classList.add("show")
    fill()
    noAnswer()
    await tapSave(noSignal)
    expect($("#spinner").classList.contains("show")).toBe(false)
  })

  describe("a second tap on Save right after a catch was stored", () => {
    it("sends nothing and leaves the message, without signal and with it", async () => {
      online(false)
      fill()
      await tapSave(noSignal)
      const next = uuid()
      for (const signal of [false, true]) {
        online(signal)
        save().click()
        await later(200)
        expect(status()).toBe(SAVED)
      }
      expect(posts).toHaveLength(1)
      expect(waiting()).toHaveLength(1)
      expect(uuid()).toBe(next)
      expect(save().disabled).toBe(false)
    })

    it("is sent again as soon as something is filled in", async () => {
      online(false)
      fill()
      await tapSave(noSignal)
      type("weight", "4") // no species: the angler has to be told
      await tapSave(noSignal)
      expect(status()).toBe(NOT_SAVED)
      pick("Walleye")
      await tapSave(noSignal)
      expect(status()).toBe(SAVED)
      expect(waiting().map(({ fish_id, size }) => [fish_id, size.weight]).sort()).toEqual([["1", "3.5"], ["2", "4"]])
    })

    it("on the page the browser kept is not swallowed, because the message is gone", async () => {
      online(false)
      fill()
      await tapSave(noSignal)
      window.dispatchEvent(Object.assign(new Event("pageshow"), { persisted: true }))
      await tapSave(noSignal)
      expect(status()).toBe(NOT_SAVED)
    })
  })

  // In the logbook the card of waiting catches appears above the form and pushes
  // the message down, off the screen or behind the bars.
  describe("brings the message into view", () => {
    let order
    beforeEach(() => {
      order = []
      sender.page = { confirmed() {}, changed: () => order.push("card") }
      vi.spyOn(Element.prototype, "scrollIntoView").mockImplementation(function (options) {
        order.push([this.getAttribute("role"), this.textContent, options])
      })
    })
    afterEach(() => { sender.page = null })

    it.each([
      ["saved", SAVED, {}, () => {}],
      ["not saved", NOT_SAVED, { notes: "By the dock" }, () => {}],
      ["changed meanwhile", EDITED, {}, () => type("weight", "5")],
    ])("%s: once the card above is drawn, and not under the second tap of a double tap", async (_name, text, values, meanwhile) => {
      fill(values)
      field("weight").focus()
      noAnswer()
      await tapSave(hangs)
      meanwhile()
      await later(19_980)
      expect(status()).toBe(text)
      const scrolls = () => order.filter((step) => step !== "card")
      await later(400)
      expect(scrolls()).toEqual([])
      order.length = 0
      await later(200)
      expect(order).toEqual(["card", ["status", text, { block: "center" }]])
      expect(document.activeElement).toBe(field("weight"))
    })

    it("not for a page that opens or a save that is answered", async () => {
      fill()
      await tapSave(kept)
      await later(1_000)
      expect(order).toEqual([])
    })

    it("works where no page listens to the sender", async () => {
      sender.page = null
      online(false)
      fill()
      await tapSave(noSignal)
      await later(600)
      expect(order).toEqual([["status", SAVED, { block: "center" }]])
    })
  })

  describe("something changed while Save was waiting", () => {
    const tick = (checked) => {
      field("public").checked = checked
      field("public").dispatchEvent(new Event("input", { bubbles: true }))
    }

    it.each([[false, true], [true, false]])("the share box, from %s to %s: what was sent is queued, the change stays in the form", async (before, after) => {
      fill()
      field("public").checked = before
      const sent = uuid()
      await tapSave(hangs)
      tick(after)
      noAnswer()
      await later(20_000)

      expect(posts[0]["catch[public]"]).toBe(before ? "1" : "0")
      expect(waiting()).toMatchObject([{ uuid: sent, share: before, fish_id: "1", size: { length: "18", weight: "3.5" } }])
      expect(status()).toBe(EDITED)
      expect(field("public").checked).toBe(after)
      expect([field("fish_id").value, field("weight").value]).toEqual(["1", "3.5"])
      expect(uuid()).not.toBe(sent)
      expect($("[name=from], [name^=prefill]")).toBeNull()
    })

    // One fish's share choice never carries over to the next.
    it("the tick untouched and the weight changed: the tick goes, the weight stays", async () => {
      fill()
      field("public").checked = true
      await tapSave(hangs)
      type("weight", "5")
      noAnswer()
      await later(20_000)
      expect(waiting()).toMatchObject([{ share: true, size: { weight: "3.5" } }])
      expect([status(), field("weight").value, field("public").checked]).toEqual([EDITED, "5", false])
    })

    it("the box ticked and the weight changed: both stay", async () => {
      fill()
      await tapSave(hangs)
      type("weight", "5")
      tick(true)
      noAnswer()
      await later(20_000)
      expect(waiting()).toMatchObject([{ share: false }])
      expect([status(), field("weight").value, field("public").checked]).toEqual([EDITED, "5", true])
    })

    it("nothing but the focus: the form is cleared as always", async () => {
      fill()
      await tapSave(hangs)
      for (const event of ["input", "change", "blur"]) field("length").dispatchEvent(new Event(event, { bubbles: true }))
      noAnswer()
      await later(20_000)
      expect([status(), field("length").value]).toEqual([SAVED, ""])
    })

    // After a refused save the attributes hold what it sent, and Turbo's Back
    // copies them. The screen keeps what it shows.
    it("a copy of the page has none of the refused values, and the screen all it had", async () => {
      fill({ weight: "", bait_used: "" })
      for (const [name, old] of [["weight", "3.5"], ["bait_used", "Old bait"], ["notes", "Old notes"], ["weather_conditions", "Old"]]) {
        field(name).setAttribute("value", old)
      }
      field("notes").value = field("weather_conditions").value = ""
      $("#species").setAttribute("value", "Bluegill")
      field("public").setAttribute("checked", "")
      field("public").checked = true
      const untouched = field("length") // shown from its attribute, never typed in
      untouched.replaceWith(untouched.cloneNode()) // which nobody typed in
      field("length").setAttribute("value", "18")
      field("weight").value = "2"

      await tapSave(hangs)
      pick("Walleye")
      noAnswer()
      await later(20_000)

      expect(status()).toBe(EDITED)
      expect(waiting()).toMatchObject([{ fish_name: "Bluegill", size: { length: "18", weight: "2" } }])
      expect([field("fish_id").value, $("#species").value]).toEqual(["2", "Walleye"])
      expect([field("weight").value, field("length").value, field("caught_at").value]).toEqual(["2", "18", OPENED])
      for (const old of [...["weight", "length", "bait_used", "weather_conditions", "notes"].map(field), $("#species")]) {
        expect(old.getAttribute("value")).toBe("")
      }
      expect(field("public").hasAttribute("checked")).toBe(false)
    })

    it("a field, and Save then logs it as another catch", async () => {
      online(false)
      fill()
      await tapSave(hangs)
      type("weight", "5")
      await later(20_000)
      await tapSave(noSignal)
      expect(waiting().map(({ size }) => size.weight).sort()).toEqual(["3.5", "5"])
      expect(status()).toBe(SAVED)
      expect(field("weight").value).toBe("")
    })

    it("a species typed but not picked yet stays too", async () => {
      fill()
      await tapSave(hangs)
      $("#species").value = "Wal"
      $("#species").dispatchEvent(new Event("input", { bubbles: true }))
      noAnswer()
      await later(20_000)
      expect([status(), $("#species").value]).toEqual([EDITED, "Wal"])
      expect(waiting()).toMatchObject([{ fish_id: "1", fish_name: "Bluegill" }])
    })

    it("a photo picked meanwhile stays and is not promised", async () => {
      fill()
      await tapSave(hangs)
      withPhoto()
      field("photo").dispatchEvent(new Event("change", { bubbles: true }))
      noAnswer()
      await later(20_000)
      expect(status()).toBe(EDITED)
      expect(waiting()).toHaveLength(1)
      expect(field("photo").files).toHaveLength(1)
    })

    it("notes that were sent keep the whole form, also when they were deleted since", async () => {
      fill({ notes: "By the dock" })
      const sent = uuid()
      await tapSave(hangs)
      type("notes", "")
      await later(20_000)
      expect([status(), uuid(), waiting()]).toEqual([NOT_SAVED, sent, []])
    })

    it("is only what changed since the last tap", async () => {
      online(false)
      fill()
      type("notes", "By the dock")
      await tapSave(noSignal)
      type("notes", "")
      await tapSave(noSignal)
      expect(status()).toBe(SAVED)
      expect(field("fish_id").value).toBe("")
    })
  })

  // Turbo's Back shows a copy of the page made from its attributes, which hold
  // what the server filled in: the prefill, or everything a refused save sent.
  it("after the clear, a copy of the page has none of the old values either", async () => {
    fill()
    for (const name of ["weight", "length", "bait_used", "weather_conditions", "caught_at"]) field(name).setAttribute("value", field(name).value || "old")
    $("#species").setAttribute("value", "Bluegill")
    field("public").setAttribute("checked", "")
    field("weather_conditions").value = ""
    vi.setSystemTime(new Date("2026-06-01T09:41:59Z"))
    noAnswer()
    await tapSave(noSignal)

    // jsdom copies what was typed into native fields; Material's keep only these.
    for (const old of [...["weight", "length", "bait_used", "weather_conditions"].map(field), $("#species")]) {
      expect(old.getAttribute("value")).toBe("")
    }
    expect(field("caught_at").getAttribute("value")).toBe("2026-06-01T09:41")
    expect(field("public").hasAttribute("checked")).toBe(false)
    $("#new_catch").replaceWith($("#new_catch").cloneNode(true))
    await settle()
    for (const name of ["fish_id", "weight", "length", "bait_used", "weather_conditions"]) expect(field(name).value).toBe("")
    expect($("#species").value).toBe("")
    expect(field("public").checked).toBe(false)
    expect(field("caught_at").value).toBe("2026-06-01T09:41")
    field("spot_id").value = "4"
    field("spot_id").dispatchEvent(new Event("change", { bubbles: true }))
    expect(field("bait_used").value).toBe("Frog")
  })

  describe("does not queue", () => {
    const keepsTheForm = async (lost = noSignal) => {
      const before = [...form().elements].map(({ value, checked }) => [value, checked])
      const sent = uuid()
      await tapSave(lost)
      expect(status()).toBe(NOT_SAVED)
      expect(localStorage).toHaveLength(0)
      expect(server.calls).toEqual([])
      expect([...form().elements].map(({ value, checked }) => [value, checked])).toEqual(before)
      expect(uuid()).toBe(sent)
      expect(save().disabled).toBe(false)
    }

    it.each([
      ["notes", { notes: "By the dock" }],
      ["conditions", { weather_conditions: "Overcast" }],
      ["a size of 0", { weight: "0" }],
      ["a length below 0", { length: "-1" }],
      ["a length of 0", { length: "0" }],
      ["an empty \"When?\"", { caught_at: "" }],
      ["a time in the future", { caught_at: "2026-06-01T06:06" }],
      ["a time too old", { caught_at: "2026-05-25T05:59" }],
    ])("%s", async (_what, values) => {
      fill(values)
      await keepsTheForm()
    })

    it("a photo", async () => {
      fill()
      withPhoto()
      await keepsTheForm()
    })

    it("no species", async () => {
      field("weight").value = "2"
      await keepsTheForm()
    })

    it("when the phone refuses to store it", async () => {
      fill()
      vi.spyOn(Storage.prototype, "setItem").mockImplementation(() => { throw new DOMException("full", "QuotaExceededError") })
      await keepsTheForm()
    })

    it("when the page names no angler", async () => {
      fill()
      signedIn(null)
      await keepsTheForm()
    })

    it("and saves with signal on the next tap, under the same uuid", async () => {
      fill({ notes: "By the dock" })
      const sent = uuid()
      await tapSave(noSignal)
      await tapSave(logged)
      expect(posts.map((post) => post.client_uuid)).toEqual([sent, sent])
      expect(posts[1]).toMatchObject({ "catch[notes]": "By the dock" })
      expect(posts[1]).not.toHaveProperty("late")
      expect(localStorage).toHaveLength(0)
    })
  })

  // S2F-230: catch_zone_controller.js opened "When?" in the phone's own time.
  describe("\"When?\" is the phone's time when the form has a zone", () => {
    const openIn = async (zone, opened, now) => {
      process.env.TZ = zone
      expect(new Date().getTimezoneOffset()).not.toBe(0)
      if (now) vi.setSystemTime(new Date(now))
      await open({ zone, opened })
    }

    it("a local time is queued as its moment", async () => {
      await openIn("America/Los_Angeles", "2026-05-31T23:00")
      fill()
      noAnswer()
      await tapSave(noSignal)
      // With its zone since S2F-231.
      expect(waiting()).toMatchObject([{ caught_at: "2026-06-01T06:00:00.000Z", zone: "America/Los_Angeles" }])
      expect(server.calls[0].body.catch).toMatchObject({ caught_at: "2026-06-01T06:00:00.000Z", caught_at_zone: "America/Los_Angeles" })
    })

    it("the cleared form shows the phone's time", async () => {
      await openIn("America/Los_Angeles", "2026-05-31T23:00")
      fill()
      vi.setSystemTime(new Date("2026-06-01T09:41:59Z"))
      noAnswer()
      await tapSave(noSignal)
      expect([field("caught_at").value, field("caught_at").getAttribute("value")]).toEqual(["2026-06-01T02:41", "2026-06-01T02:41"])
      expect(field("caught_at_zone").value).toBe("America/Los_Angeles")
    })

    it.each([
      ["America/New_York", "2026-11-01T01:30", "2026-11-01T05:30:00.000Z", "2026-11-01T12:00Z"],
      ["America/Los_Angeles", "2026-11-01T01:30", "2026-11-01T08:30:00.000Z", "2026-11-01T12:00Z"],
      ["America/New_York", "2026-03-08T02:30", "2026-03-08T07:30:00.000Z", "2026-03-08T12:00Z"],
      ["America/Los_Angeles", "2026-03-08T02:30", "2026-03-08T10:30:00.000Z", "2026-03-08T12:00Z"],
    ])("reads both clock changes as the server does: %s, %s", async (zone, typed, moment, now) => {
      await openIn(zone, typed, now)
      fill()
      noAnswer()
      await tapSave(noSignal)
      expect(waiting()).toMatchObject([{ caught_at: moment }])
    })

    it("an empty When? is still not queued", async () => {
      await openIn("America/Los_Angeles", "2026-05-31T23:00")
      fill({ caught_at: "" })
      await tapSave(noSignal)
      expect([status(), waiting()]).toEqual([NOT_SAVED, []])
    })

    it.each([["the future", "2026-05-31T23:06"], ["over 7 days ago", "2026-05-24T22:59"]])("a time in %s is not queued", async (_when, time) => {
      await openIn("America/Los_Angeles", "2026-05-31T23:00")
      fill({ caught_at: time })
      await tapSave(noSignal)
      expect([status(), waiting()]).toEqual([NOT_SAVED, []])
    })

    it("a blank zone (none from the browser) leaves the time in UTC", async () => {
      process.env.TZ = "America/Los_Angeles"
      await open({ zone: "" })
      fill()
      noAnswer()
      await tapSave(noSignal)
      expect(waiting()).toMatchObject([{ caught_at: OPENED }])
      expect(waiting()[0]).not.toHaveProperty("zone")
      expect(field("caught_at").value).toBe(OPENED)
    })
  })

  describe("\"When?\" is UTC", () => {
    const inLosAngeles = () => {
      process.env.TZ = "America/Los_Angeles"
      expect(new Date().getTimezoneOffset()).not.toBe(0)
    }

    it("queues the untouched default time on a phone in Los Angeles", async () => {
      inLosAngeles()
      fill()
      noAnswer()
      await tapSave(noSignal)
      expect(waiting()).toMatchObject([{ caught_at: OPENED }])
      expect(field("caught_at").value).toBe(OPENED)
    })

    it("a time over 7 days old is not queued on a phone in Los Angeles", async () => {
      inLosAngeles()
      fill({ caught_at: "2026-05-25T05:59" })
      await tapSave(noSignal)
      expect(waiting()).toEqual([])
      expect(status()).toBe(NOT_SAVED)
    })

    it("a time in the future is not queued on a phone east of London", async () => {
      process.env.TZ = "Pacific/Auckland"
      expect(new Date().getTimezoneOffset()).not.toBe(0)
      fill({ caught_at: "2026-06-01T07:00" })
      await tapSave(noSignal)
      expect(waiting()).toEqual([])
    })

    it("exactly 7 days old is queued", async () => {
      vi.setSystemTime(new Date("2026-06-01T06:00:00Z"))
      fill({ caught_at: "2026-05-25T06:00" })
      noAnswer()
      save().click()
      next.push(noSignal)
      await later(0)
      expect(waiting()).toHaveLength(1)
    })

    it("allows a phone clock up to 5 minutes slow", async () => {
      vi.setSystemTime(new Date("2026-06-01T05:55:00Z"))
      fill()
      noAnswer()
      next.push(noSignal)
      save().click()
      await later(0)
      expect(waiting()).toHaveLength(1)
    })
  })

  describe("a new uuid", () => {
    it("on connect, on pageshow and after a save", async () => {
      const seen = [uuid()]
      const differs = () => {
        expect(uuid()).toMatch(UUID)
        expect(seen).not.toContain(uuid())
        seen.push(uuid())
      }
      const shown = (persisted) => window.dispatchEvent(Object.assign(new Event("pageshow"), { persisted }))

      // Back to Turbo's copy of the page: the same form, connected again.
      const copy = $("#new_catch").cloneNode(true)
      copy.querySelector("[role=status]").textContent = NOT_SAVED
      $("#new_catch").replaceWith(copy)
      await settle()
      differs()
      expect(status()).toBe("")

      shown(false)
      expect(uuid()).toBe(seen.at(-1))
      shown(true)
      differs()

      fill()
      await tapSave(kept)
      expect(posts.at(-1).client_uuid).toBe(seen.at(-1))
      differs()

      noAnswer()
      await tapSave(noSignal)
      expect(status()).toBe(SAVED)
      differs()
    })

    it("not after an answer that refused the catch", async () => {
      fill()
      const sent = uuid()
      await tapSave(refused)
      expect(uuid()).toBe(sent)
      expect(status()).toBe("")
      expect(localStorage).toHaveLength(0)
      expect(save().disabled).toBe(false)
    })

    it("two saves in a row without signal are two catches", async () => {
      online(false)
      fill()
      await tapSave(noSignal)
      fill()
      await tapSave(noSignal)
      expect(new Set(waiting().map((item) => item.uuid)).size).toBe(2)
    })
  })

  it("an answer cut off half way is a lost reply: the same catch waits", async () => {
    fill()
    const sent = uuid()
    noAnswer()
    await tapSave(cutOff)
    expect(waiting()).toMatchObject([{ uuid: sent, attempted: true }])
    expect(status()).toBe(SAVED)
  })

  it("without a photo, stops after 20 seconds, then queues or keeps the form", async () => {
    fill()
    noAnswer()
    await tapSave(hangs)
    expect(save().disabled).toBe(true)
    await later(19_970)
    expect([status(), waiting(), save().disabled]).toEqual(["", [], true])
    await later(20)
    expect(status()).toBe(SAVED)
    expect(waiting()).toHaveLength(1)
    expect(save().disabled).toBe(false)

    fill({ notes: "By the dock" })
    await tapSave(hangs)
    expect(status()).toBe("")
    await later(20_000)
    expect(status()).toBe(NOT_SAVED)
    expect(waiting()).toHaveLength(1)
    expect(field("notes").value).toBe("By the dock")
    expect(save().disabled).toBe(false)
  })

  it("the 20 seconds start again with each save", async () => {
    fill({ notes: "By the dock" })
    await tapSave(noSignal)
    await later(15_000)
    await tapSave(hangs)
    await later(15_000)
    expect(status()).toBe("")
    await later(5_000)
    expect(status()).toBe(NOT_SAVED)
  })

  it("an answer after a save that was stopped is the server's, not a lost signal", async () => {
    fill()
    field("notes").value = "By the dock"
    await tapSave(hangs)
    await later(20_000)
    expect(status()).toBe(NOT_SAVED)
    field("notes").value = ""
    await tapSave(refused)
    await later(60_000)
    expect(status()).toBe("")
    expect(waiting()).toEqual([])
  })

  it("the 20 seconds of a save tapped earlier do not count for the one after it", async () => {
    fill()
    let answer
    await tapSave(hangs)
    await later(15_000)
    next.push(() => new Promise((resolve) => { answer = resolve }))
    form().requestSubmit()
    await later(10_000)
    answer(refused())
    await settle()
    expect(status()).toBe("")
    expect(waiting()).toEqual([])
  })

  it("a form with a photo is never stopped by the timer", async () => {
    fill()
    withPhoto()
    let answer, signal
    await tapSave((options) => new Promise((resolve) => { answer = resolve; signal = options.signal }))
    await later(600_000)
    expect(signal.aborted).toBe(false)
    expect(save().disabled).toBe(true)
    expect(status()).toBe("")

    answer(logged())
    await settle()
    expect(form()).toBeNull()
    expect(localStorage).toHaveLength(0)
  })

  it("a form that left the page lets go of its timer", async () => {
    fill()
    let signal
    await tapSave((options) => { signal = options.signal; return hangs(options) })
    form().remove()
    await later(60_000)
    expect(signal.aborted).toBe(false)
    expect(waiting()).toEqual([])
  })

  it("a second save while the first is on its way keeps the form's one uuid", async () => {
    fill()
    const sent = uuid()
    let answer
    await tapSave(() => new Promise((resolve) => { answer = resolve }))
    noAnswer()
    next.push(hangs)
    form().requestSubmit()
    await settle()
    answer(kept())
    await settle()
    expect(uuid()).toBe(sent)
    await later(20_000)
    expect(waiting()).toMatchObject([{ uuid: sent }])
  })

  it("asks the sender to try, so a page left open sends it when the signal returns", async () => {
    const send = vi.spyOn(sender, "send")
    online(false)
    fill()
    await tapSave(noSignal)
    expect(send).toHaveBeenCalledTimes(1)
    expect(server.calls).toEqual([])
    // The first try may have arrived.
    expect(waiting()).toMatchObject([{ attempted: true, error: null }])

    server.next.push(({ body }) => reply(200, { client_uuid: body.client_uuid, result: "already_saved" }))
    online(true)
    await later(30_000)
    expect(waiting()).toEqual([])
  })
})
