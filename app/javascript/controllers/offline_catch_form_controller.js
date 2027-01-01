import { Controller } from "@hotwired/stimulus"
import { currentQueue, newItem, timeOf, uuid } from "../offline_queue/queue"
import { sender } from "../offline_queue/sender"
import { fieldTime } from "./catch_zone_controller"

const PATIENCE = 20_000
const SLOW_CLOCK = 300_000 // 5 minutes: how far ahead of this phone's clock "When?" may be
const MAX_AGE = 604_800_000 // 7 days: ClientCatch::MAX_AGE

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
    if (this.content === this.cleared) event.preventDefault()
  }

  // A photo may take longer than that and still arrive.
  start({ detail: { formSubmission } }) {
    this.submission = formSubmission
    this.gaveUp = false
    this.tapped = this.content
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

  // Keeps what was sent, and readies the form for the next fish: empty, at the
  // same spot and now, or as the angler changed it meanwhile. The share tick
  // stays only when it was set since: it was for the last fish. The attributes go
  // either way: Turbo's Back shows a copy made from them, and after a refused
  // save they hold all that was sent.
  lost(sent) {
    document.getElementById("spinner")?.classList.remove("show")
    const item = this.simpleCatch(sent)
    if (!item || !currentQueue()?.add(item)) return this.say("notSaved")

    const edited = this.content !== this.tapped
    for (const field of this.element.querySelectorAll("[name=from], [name^=prefill]")) field.remove()
    if (!edited) for (const outlet of [this.comboboxOutlet, ...this.catchPrefillOutlets]) outlet.clear()
    // Each text field, the species box included.
    for (const field of this.element.querySelectorAll("[label]:not([name*=spot])")) {
      const { value } = field
      const blank = field.type === "datetime-local" ? fieldTime(new Date(), sent.caught_at_zone) : ""
      field.setAttribute("value", blank) // changes a field nobody typed in
      field.value = edited ? value : blank
    }
    const share = this.element.querySelector("[name*=public][value='1']")
    const ticked = share.checked && !item.share
    share.removeAttribute("checked")
    share.checked = ticked

    this.renew()
    this.say(edited ? "edited" : "saved")
    this.cleared = edited || this.content
    sender.send()
  }

  // The catch as the queue keeps it, or nothing when it has more than that, or
  // when the server would refuse it later, with the form long empty.
  // With a zone "When?" is the phone's time (S2F-230), kept as its moment, and
  // the zone beside it.
  simpleCatch({ client_uuid, fish_id, spot_id, bait_used, length, weight, caught_at, caught_at_zone, notes, weather_conditions, photo, public: share }) {
    if (caught_at_zone && caught_at) caught_at = new Date(caught_at).toISOString()
    const age = Date.now() - timeOf({ caught_at })
    if (!fish_id || photo || notes || weather_conditions || (length && !(length > 0)) || (weight && !(weight > 0))
      || !(age >= -SLOW_CLOCK && age <= MAX_AGE)) return

    // From the list: the box may hold anything the angler typed since.
    const { label } = this.element.querySelector(`[data-value="${fish_id}"]`).dataset
    return {
      ...newItem({ fishId: fish_id, fishName: label, spotId: spot_id, bait: bait_used, zone: caught_at_zone }),
      uuid: client_uuid, size: { length, weight }, caught_at, share: share === "1", attempted: true,
    }
  }

  // All that is in the form, a species typed but not picked included.
  get content() {
    return JSON.stringify([read(new FormData(this.element)), this.comboboxOutlet.inputTarget.value])
  }

  renew() {
    this.uuidTarget.value = uuid()
  }

  // The texts are in the page (catches/_form). In the logbook the first waiting
  // catch draws a card above the form, which pushes the text away: so it is
  // brought back into view, after the second tap of a double tap, or that would
  // land on whatever is under the finger by then.
  say(name) {
    this.statusTarget.textContent = this.statusTarget.dataset[name] // none for ""
    if (name) setTimeout(() => {
      sender.page?.changed()
      this.statusTarget.scrollIntoView({ block: "center" })
    }, 500)
  }
}
