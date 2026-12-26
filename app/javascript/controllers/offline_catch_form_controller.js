import { Controller } from "@hotwired/stimulus"
import { currentQueue, newItem, timeOf, uuid } from "../offline_queue/queue"
import { sender } from "../offline_queue/sender"

const PATIENCE = 20_000
const MINUTE = 60_000
const SLOW_CLOCK = 5 * MINUTE // how far ahead of this phone's clock "When?" may be
const MAX_AGE = 7 * 24 * 60 * MINUTE // ClientCatch::MAX_AGE
const SAVED = "Saved on this phone. It will be sent when you have signal."
const NOT_SAVED = "Not saved yet. Keep this page open and tap Save again when you have signal."

// The "Log a catch" form when the signal drops (S2F-203, flag
// offline_catch_queue): a simple catch is kept on the phone, which sends it
// later (offline_queue/sender.js); any other stays in the form, and the page
// says it isn't saved. With signal the form goes through Turbo as always, plus
// a UUID, so that a save whose reply was lost logs one catch.
export default class extends Controller {
  static targets = ["uuid", "status"]
  static outlets = ["combobox", "catch-prefill"]

  // Also for the copy of the page that Turbo shows after Back.
  connect() {
    this.renew()
    this.say("")
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  // After Back to a page the browser itself kept.
  shown({ persisted }) {
    if (persisted) this.connect()
  }

  // A photo may take longer than that and still arrive.
  start({ detail: { formSubmission } }) {
    this.submission = formSubmission
    this.gaveUp = false
    this.say("")
    clearTimeout(this.timer)
    if (this.values.photo.name) return

    this.timer = setTimeout(() => {
      this.gaveUp = true
      formSubmission.fetchRequest.cancel()
    }, PATIENCE)
  }

  // Lost: no answer at all (`error`), none in time, or one cut off half way.
  // Any answer that arrived is the page's to show, as today.
  async end({ detail: { formSubmission, success, fetchResponse, error } }) {
    try {
      await fetchResponse?.responseHTML
    } catch {
      error = true
    }
    if (formSubmission !== this.submission) return // tapped again meanwhile

    if (error || this.gaveUp) this.lost()
    else if (success) this.renew()
  }

  // private

  lost() {
    document.getElementById("spinner")?.classList.remove("show")
    const item = this.simpleCatch()
    if (!item || !currentQueue()?.add(item)) return this.say(NOT_SAVED)

    this.clear()
    this.renew()
    this.say(SAVED)
    sender.send()
  }

  // The catch as the queue keeps it, or nothing when it has more than that, or
  // when the server would refuse it later, with the form long empty.
  simpleCatch() {
    const { fish_id, spot_id, bait_used, length, weight, caught_at, notes, weather_conditions, photo, public: share } = this.values
    const age = Date.now() - timeOf({ caught_at })
    if (!fish_id || photo.name || notes || weather_conditions) return
    if ([length, weight].some((size) => size && !(size > 0)) || !(age >= -SLOW_CLOCK && age <= MAX_AGE)) return

    // From the list: the box may hold anything the angler typed since.
    const { label } = this.element.querySelector(`[data-value="${fish_id}"]`).dataset
    return {
      ...newItem({ fishId: fish_id, fishName: label, spotId: spot_id, bait: bait_used }),
      uuid: this.uuidTarget.value, size: { length, weight }, caught_at, share: share === "1", attempted: true,
    }
  }

  // Ready for the next fish: at the same spot, not shared, now.
  clear() {
    this.element.querySelectorAll("[name=from], [name^=prefill]").forEach((field) => field.remove())
    for (const name of ["length", "weight", "bait_used"]) this.field(name).value = ""
    this.field("caught_at").value = new Date().toISOString().slice(0, 16)
    this.field("public").checked = false
    for (const outlet of [...this.comboboxOutlets, ...this.catchPrefillOutlets]) outlet.clear()
  }

  // Each catch[...] field as the form would send it. The share box comes after
  // its hidden 0, so its 1 wins.
  get values() {
    return Object.fromEntries([...new FormData(this.element)].map(([name, value]) => [name.slice(6, -1), value]))
  }

  // Not the hidden 0 before the share box.
  field(name) {
    return this.element.querySelector(`[name="catch[${name}]"]:not([type=hidden])`)
  }

  renew() {
    this.uuidTarget.value = uuid()
  }

  say(text) {
    this.statusTarget.textContent = text
  }
}
