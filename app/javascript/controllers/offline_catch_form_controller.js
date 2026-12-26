import { Controller } from "@hotwired/stimulus"
import { currentQueue, newItem, timeOf, uuid } from "../offline_queue/queue"
import { sender } from "../offline_queue/sender"

const PATIENCE = 20_000
const MINUTE = 60_000
const SLOW_CLOCK = 5 * MINUTE // how far ahead of this phone's clock "When?" may be
const MAX_AGE = 7 * 24 * 60 * MINUTE // ClientCatch::MAX_AGE

// The catch[...] fields of a form or of what it sent, by name, a photo by its
// file name. The share box comes after its hidden 0, so its 1 wins.
const read = (data) => Object.fromEntries([...data].map(([name, value]) => [name.replace(/^catch\[|]$/g, ""), value.name ?? value]))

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
    this.cleared = false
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

  // The second tap of a double tap: that catch is stored and this form empty.
  submit(event) {
    if (this.cleared) event.preventDefault()
  }

  edit() {
    this.edited = true
    this.cleared = false
  }

  // A photo may take longer than that and still arrive.
  start({ detail: { formSubmission } }) {
    this.submission = formSubmission
    this.gaveUp = this.edited = false
    this.say("")
    clearTimeout(this.timer)
    if (read(formSubmission.body).photo) return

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

    if (error || this.gaveUp) this.lost(read(formSubmission.body))
    else if (success) this.renew()
  }

  // private

  // Keeps what was sent. What the angler changed since stays in the form.
  lost(sent) {
    document.getElementById("spinner")?.classList.remove("show")
    const item = this.simpleCatch(sent)
    if (!item || !currentQueue()?.add(item)) return this.say("notSaved")

    this.element.querySelectorAll("[name=from], [name^=prefill]").forEach((field) => field.remove())
    this.renew()
    this.say(this.edited ? "edited" : "saved")
    if (!this.edited) this.clear()
    sender.send()
  }

  // The catch as the queue keeps it, or nothing when it has more than that, or
  // when the server would refuse it later, with the form long empty.
  simpleCatch({ client_uuid, fish_id, spot_id, bait_used, length, weight, caught_at, notes, weather_conditions, photo, public: share }) {
    const age = Date.now() - timeOf({ caught_at })
    if (!fish_id || photo || notes || weather_conditions) return
    if ([length, weight].some((size) => size && !(size > 0)) || !(age >= -SLOW_CLOCK && age <= MAX_AGE)) return

    // From the list: the box may hold anything the angler typed since.
    const { label } = this.element.querySelector(`[data-value="${fish_id}"]`).dataset
    return {
      ...newItem({ fishId: fish_id, fishName: label, spotId: spot_id, bait: bait_used }),
      uuid: client_uuid, size: { length, weight }, caught_at, share: share === "1", attempted: true,
    }
  }

  // Ready for the next fish: at the same spot, not shared, now. The attributes
  // too: Turbo's Back shows a copy made from them, and after a refused save they
  // hold all that was sent.
  clear() {
    for (const name of ["length", "weight", "bait_used", "weather_conditions", "notes", "caught_at"]) {
      const field = this.field(name)
      field.value = name === "caught_at" ? new Date().toISOString().slice(0, 16) : ""
      field.setAttribute("value", field.value)
    }
    const share = this.field("public")
    share.checked = false
    share.removeAttribute("checked")
    for (const outlet of [...this.comboboxOutlets, ...this.catchPrefillOutlets]) outlet.clear()
    this.cleared = true
  }

  // Not the hidden 0 before the share box.
  field(name) {
    return this.element.querySelector(`[name="catch[${name}]"]:not([type=hidden])`)
  }

  renew() {
    this.uuidTarget.value = uuid()
  }

  // The texts are in the page (catches/_form).
  say(name) {
    this.statusTarget.textContent = this.statusTarget.dataset[name] ?? ""
  }
}
