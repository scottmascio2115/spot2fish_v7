import { describe, it, expect, afterEach } from "vitest"
import CatchPrefillController from "../../../app/javascript/controllers/catch_prefill_controller.js"
import { mount, teardown } from "../test_helper.js"

// S2F-100: the catch form carries the angler's own recent bait per spot; a
// spot change moves a bait the angler has not edited along with it.
const BAITS = { 7: "Wacky Senko", 9: 'Chatter "bait" <b>' }

const html = ({ bait = "Wacky Senko", spotNote = true, baitNote = true } = {}) => `
  <form data-controller="catch-prefill"
        data-catch-prefill-baits-value='${JSON.stringify(BAITS).replace(/'/g, "&#39;")}'
        data-catch-prefill-bait-value="${bait}">
    <select data-action="change->catch-prefill#spotChanged">
      <option value="">No spot</option>
      <option value="7" ${bait ? "selected" : ""}>Home Pond</option>
      <option value="8">Dry Creek</option>
      <option value="9">Back Bay</option>
    </select>
    <p data-catch-prefill-target="note" ${spotNote || baitNote ? "" : "hidden"}>
      ${spotNote ? '<span data-catch-prefill-target="spotNote">Spot from your last catch: Home Pond.</span>' : ""}
      <span data-catch-prefill-target="baitNote" ${baitNote ? "" : "hidden"}>Bait from your last catch there: ${bait}.</span>
    </p>
    <input id="catch_bait_used" data-catch-prefill-target="bait" value="${bait}">
  </form>
`

describe("catch_prefill_controller", () => {
  let element, controller, select, bait, note, spotNote, baitNote

  async function setup(options) {
    ;({ element, controller } = await mount("catch-prefill", CatchPrefillController, html(options)))
    select = element.querySelector("select")
    bait = element.querySelector("#catch_bait_used")
    note = element.querySelector("[data-catch-prefill-target='note']")
    spotNote = element.querySelector("[data-catch-prefill-target='spotNote']")
    baitNote = element.querySelector("[data-catch-prefill-target='baitNote']")
  }

  const choose = (value) => {
    select.value = value
    select.dispatchEvent(new Event("change", { bubbles: true }))
  }

  afterEach(() => teardown())

  it("replaces an untouched bait with the new spot's bait", async () => {
    await setup()

    choose("9")

    expect(bait.value).toBe('Chatter "bait" <b>')
    expect(baitNote.hidden).toBe(false)
    expect(baitNote.textContent).toBe('Bait from your last catch there: Chatter "bait" <b>.')
    expect(baitNote.querySelector("b")).toBeNull()

    choose("7")
    expect(bait.value).toBe("Wacky Senko")
    expect(baitNote.textContent).toBe("Bait from your last catch there: Wacky Senko.")
  })

  it("empties an untouched bait for a spot without one or No spot", async () => {
    await setup()

    choose("8")
    expect(bait.value).toBe("")
    expect(baitNote.hidden).toBe(true)
    expect(note.hidden).toBe(true)

    choose("9")
    expect(bait.value).toBe('Chatter "bait" <b>')
    expect(note.hidden).toBe(false)

    choose("")
    expect(bait.value).toBe("")
    expect(baitNote.hidden).toBe(true)
    expect(note.hidden).toBe(true)
  })

  it("fills an empty field the server left empty", async () => {
    await setup({ bait: "", spotNote: false, baitNote: false })
    expect(note.hidden).toBe(true)

    choose("7")

    expect(bait.value).toBe("Wacky Senko")
    expect(baitNote.hidden).toBe(false)
    expect(note.hidden).toBe(false)
  })

  it("never overwrites a typed bait", async () => {
    await setup()
    bait.value = "Topwater Frog"

    choose("9")
    expect(bait.value).toBe("Topwater Frog")
    choose("7")
    expect(bait.value).toBe("Topwater Frog")
    choose("")
    expect(bait.value).toBe("Topwater Frog")
    // The sentence no longer describes the field, so it goes.
    expect(baitNote.hidden).toBe(true)
  })

  it("never overwrites a bait the angler cleared", async () => {
    await setup()
    bait.value = ""

    choose("9")

    expect(bait.value).toBe("")
  })

  it("hides the spot sentence after a spot change", async () => {
    await setup()
    expect(spotNote.hidden).toBe(false)

    choose("9")

    expect(spotNote.hidden).toBe(true)
    expect(note.hidden).toBe(false)
  })

  it("works without a spot sentence (spot from the spot page link)", async () => {
    await setup({ spotNote: false })

    expect(spotNote).toBeNull() // the server renders it only for a spot from the last catch

    choose("9")

    expect(bait.value).toBe('Chatter "bait" <b>')
    expect(note.hidden).toBe(false)
  })

  it("clear empties the bait and the note, also one that was typed, and then follows the spot again", async () => {
    for (const typed of [null, "Topwater Frog"]) {
      await setup()
      if (typed) bait.value = typed
      controller.clear()
      expect([bait.value, note.hidden]).toEqual(["", true])

      choose("9")
      expect(bait.value).toBe('Chatter "bait" <b>')
      expect([note.hidden, spotNote.hidden, baitNote.hidden]).toEqual([false, true, false])
    }
  })
})
