import { Controller } from "@hotwired/stimulus"

// The smart catch form (S2F-100, flag smart_catch_form), on a fresh "Log a
// catch" only. The server prefilled the bait from the angler's last catch at
// the preselected spot and hands over every own spot's recent bait
// (`baits`: { "<spot id>": "<bait>" }), so a spot change needs no request.
//
// A bait the angler has not edited (the field still holds what this
// controller last put there) follows the spot: the new spot's bait, or empty.
// Anything the angler typed or cleared is never overwritten. The "Spot from
// your last catch" sentence goes once they pick a spot themselves.
export default class extends Controller {
  static targets = ["bait", "note", "spotNote", "baitNote"]
  static values = { baits: Object, bait: String }

  connect() {
    this.remembered = this.baitValue
  }

  spotChanged(event) {
    if (this.hasSpotNoteTarget) this.spotNoteTarget.hidden = true
    if (this.fieldValue === this.remembered) {
      const bait = this.baitsValue[event.currentTarget.value] ?? ""
      this.baitTarget.value = bait
      this.remembered = bait
    }
    this.showBaitNote()
  }

  // The form was emptied for the next fish (S2F-203): from here the bait follows
  // the spot again.
  clear() {
    this.baitTarget.value = this.remembered = this.baitValue = ""
    this.showBaitNote()
  }

  get fieldValue() {
    return this.baitTarget.value
  }

  // The bait sentence describes the field only while it holds this
  // controller's bait. The spot sentence is gone by now, so the line shows
  // only with the bait sentence.
  showBaitNote() {
    const bait = this.fieldValue
    const shown = bait !== "" && bait === this.remembered
    this.baitNoteTarget.hidden = !shown
    if (shown) this.baitNoteTarget.textContent = `Bait from your last catch there: ${bait}.`
    this.noteTarget.hidden = !shown
  }
}
