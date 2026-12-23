import { Controller } from "@hotwired/stimulus"
import { currentQueue, newItem } from "../offline_queue/queue"
import { sender, WAITING_AFTER } from "../offline_queue/sender"

const DOUBLE_TAP = 3_000 // the server's own rule for a page without the queue (BiteModeSession::DOUBLE_TAP)
const UNDO_PAUSE = 500 // so a double tap on Undo takes back one fish
const NOT_SAVED = "Not saved. Try again when you have signal."
const CANNOT_UNDO = "Can't undo a saved catch without signal. You can delete it from your logbook later."

// Bite mode with the offline queue (S2F-201, flag offline_catch_queue): each
// tap is kept on the phone first and then sent (offline_queue/sender.js), and
// "Undo last" takes back this session's newest fish, waiting or saved.
// Without this controller the forms work as plain Turbo forms.
export default class extends Controller {
  static targets = ["status"]
  static values = { spot: String, since: String, bait: String, hint: String }

  connect() {
    this.taps = new Map() // fish id => when it was last tapped
    this.mine = new Set() // uuids tapped on this page
    this.saved = [] // this session's fish the server confirmed here, oldest first
    this.idle = this.hintValue // the line when nothing waits
    this.alert = ""
    this.undoing = false
    sender.page = this
    this.render = this.render.bind(this)
    window.addEventListener("storage", this.render)
    this.render()
  }

  disconnect() {
    window.removeEventListener("storage", this.render)
    if (sender.page === this) sender.page = null
  }

  submit(event) {
    const queue = currentQueue()
    if (!queue) return
    if (inTally(event.target)) return this.undo(event, queue)
    if (event.target.method !== "post") return // Change bait reloads the page

    event.preventDefault()
    this.tap(event.target, queue)
  }

  // Turbo could not reach the server with today's undo.
  unanswered({ target }) {
    if (inTally(target)) this.say(CANNOT_UNDO)
  }

  // The sender's page: which session this is, and what became of its fish.
  get spotId() { return this.spotValue }
  get since() { return this.sinceValue }

  confirmed(item, { tally_html: tally }) {
    if (item.undone) this.saved = this.saved.filter(({ uuid }) => uuid !== item.uuid)
    else if (this.inSession(item)) this.saved.push(item)
    if (tally && item.spot_id === this.spotValue) {
      this.element.querySelector("#bite_tally").outerHTML = tally
      // The answer carries the bait of that fish; the next one gets this page's.
      const bait = this.element.querySelector("#bite_tally [name=bait]")
      if (bait) bait.value = this.baitValue
    }
    this.say("")
  }

  changed() {
    this.render()
  }

  // private

  tap(form, queue) {
    const { elements } = form
    const choice = elements.fish_id
    const now = performance.now() // not the wall clock, which can be set back
    if (now - this.taps.get(choice.value) < DOUBLE_TAP) return

    this.taps.set(choice.value, now)
    const name = choice.selectedOptions ? choice.selectedOptions[0].text : form.querySelector("button").textContent.trim()
    const item = newItem({ fishId: choice.value, fishName: name, spotId: this.spotValue, bait: elements.bait.value })
    this.mine.add(item.uuid)
    this.idle = ""
    if (queue.add(item)) {
      sender.take(item)
      setTimeout(this.render, WAITING_AFTER + 50)
    } else {
      this.sendUnkept(item, queue)
    }
    this.say("")
  }

  // The phone would not store it: one attempt, and the truth if that fails.
  async sendUnkept(item, queue) {
    const { kind, body } = await sender.deliver(item, queue.angler)
    if (kind === "confirmed") return this.confirmed(item, body)

    this.taps.delete(item.fish_id)
    this.say(NOT_SAVED)
  }

  undo(event, queue) {
    const waiting = this.sessionWaiting(queue).pop()
    const saved = this.saved[this.saved.length - 1]
    if (waiting && !(saved?.caught_at > waiting.caught_at)) {
      event.preventDefault()
      queue.undo(waiting.uuid)
      this.taps.delete(waiting.fish_id)
      this.idle = "Removed the last catch."
      this.pauseUndo()
      this.say("")
      sender.send()
    } else if (!navigator.onLine) {
      event.preventDefault()
      this.say(CANNOT_UNDO)
    } else if (saved) {
      event.preventDefault()
      this.undoSaved(saved, queue)
    } // else a fish from before a reload: Turbo sends the form, as today
  }

  // By its UUID, so asking again after a lost reply never costs a second fish.
  async undoSaved(item, queue) {
    this.undoing = true
    this.say("")
    const undone = { ...item, undone: true }
    const { kind, body } = await sender.deliver(undone, queue.angler)
    this.pauseUndo()
    if (kind !== "confirmed") return this.say(CANNOT_UNDO)

    this.taps.delete(item.fish_id)
    this.confirmed(undone, body)
  }

  pauseUndo() {
    this.undoing = true
    setTimeout(() => {
      this.undoing = false
      this.render()
    }, UNDO_PAUSE)
  }

  say(alert) {
    this.alert = alert
    this.render()
  }

  render() {
    const queue = currentQueue()
    const count = queue ? queue.waiting().filter((item) => this.countsAsWaiting(item)).length : 0
    const line = this.alert || (count ? `Saved on this phone. ${count} waiting for signal.` : this.idle)
    // A live region: written only when it changes.
    if (this.statusTarget.textContent !== line) this.statusTarget.textContent = line

    // With the flag switched off under an open page, the tally that comes back
    // has Undo only when there is a catch to undo, and does not say so.
    const button = this.element.querySelector(".m3-bite-mode__undo")
    if (!button) return
    const something = button.dataset.saved !== "false" || this.saved.length || (queue && this.sessionWaiting(queue).length)
    button.disabled = this.undoing || !something
  }

  // Not a fish whose first attempt is still on its way.
  countsAsWaiting(item) {
    return !navigator.onLine || sender.noSignal || item.error !== null
      || Date.now() - Date.parse(item.caught_at) >= WAITING_AFTER
  }

  sessionWaiting(queue) {
    return queue.waiting().filter((item) => this.inSession(item))
  }

  // Tapped here, or on this session's page before it was reloaded.
  inSession(item) {
    return this.mine.has(item.uuid)
      || (item.spot_id === this.spotValue && Date.parse(item.caught_at) >= Number(this.sinceValue) * 1000)
  }
}

const inTally = (form) => form.closest("#bite_tally") !== null
