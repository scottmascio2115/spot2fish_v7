import { Controller } from "@hotwired/stimulus"
import { currentQueue, fromForm, newItem, oldestFirst } from "../offline_queue/queue"
import { biteLine, sortOut } from "../offline_queue/reasons"
import { sender, WAITING_AFTER } from "../offline_queue/sender"

const DOUBLE_TAP = 3_000 // the server's own rule for a page without the queue (BiteModeSession::DOUBLE_TAP)
const UNDO_PAUSE = 500 // so a double tap on Undo takes back one fish
const NOT_SAVED = "Not saved. Try again when you have signal."
const CANNOT_UNDO = "Can't undo a saved catch without signal. You can delete it from your logbook later."
const READ_AFTER = 250 // the tally, after another tab changed the queue
const READ_AGAIN = 30_000 // the same, when there was no signal for it

// Bite mode with the offline queue (S2F-201, flag offline_catch_queue): each
// tap is kept on the phone first and then sent (offline_queue/sender.js), and
// "Undo last" takes back this session's newest fish, waiting or saved.
// Without this controller the forms work as plain Turbo forms.
export default class extends Controller {
  static targets = ["status"]
  static values = { spot: String, since: String, bait: String, hint: String }

  connect() {
    this.taps = new Map() // fish id => when it was last tapped, by both clocks
    this.mine = new Set() // uuids tapped on this page
    this.saved = [] // this session's fish the server confirmed, whichever tab sent them, oldest first
    this.idle = this.hintValue // the line when nothing waits
    this.alert = ""
    this.undoing = false
    this.redraws = []
    sender.page = this
    this.render = this.render.bind(this)
    window.addEventListener("storage", this.elsewhere)
    // Whoever swaps the tally, today's undo included, brings a new Undo button.
    this.swaps = new MutationObserver(this.render)
    this.swaps.observe(this.element, { childList: true })
    this.render()
    this.renderLater() // for fish tapped just before a reload
  }

  disconnect() {
    window.removeEventListener("storage", this.elsewhere)
    this.swaps.disconnect()
    clearTimeout(this.reader)
    this.redraws.forEach(clearTimeout)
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
    else if (this.inSession(item)) this.keepSaved(item)
    if (tally && item.spot_id === this.spotValue) {
      this.tally.outerHTML = tally
      // The answer carries the bait of that fish; the next one gets this page's.
      const bait = this.tally.querySelector("[name=bait]")
      if (bait) bait.value = this.baitValue
    }
    this.say("")
  }

  changed() {
    this.render()
  }

  // private

  get tally() { return this.element.querySelector("#bite_tally") }
  get undoButton() { return this.element.querySelector(".m3-bite-mode__undo") }

  // Another tab changed the queue. When it took a fish of this session away,
  // the fish was saved there, unless it was undone, never sent or refused.
  elsewhere = (event) => {
    const item = currentQueue()?.removedElsewhere(event)
    if (item?.attempted && this.inSession(item)) {
      if (!item.undone && !item.error) this.keepSaved(item)
      this.readTally()
    }
    this.render()
  }

  // In the order of the taps, not of the answers.
  keepSaved(item) {
    this.saved = [...this.saved, item].sort(oldestFirst)
  }

  // Reads this session's page again for its tally: a GET, so no fish is sent
  // for it. A moment later, so several changes at once are one read.
  readTally(wait = READ_AFTER) {
    clearTimeout(this.reader)
    this.reader = setTimeout(async () => {
      const old = this.tally
      const session = new URLSearchParams({ spot_id: this.spotValue, since: this.sinceValue, bait: this.baitValue })
      try {
        const page = new DOMParser().parseFromString(await (await fetch(`/catches/bite?${session}`)).text(), "text/html")
        const tally = page.querySelector("#bite_tally")
        if (this.tally !== old) this.readTally() // an answer came first, and may be newer
        // Not when somebody else signed in meanwhile.
        else if (tally && page.querySelector('meta[name="angler-id"]')?.content === currentQueue()?.angler) old.replaceWith(tally)
      } catch {
        if (this.element.isConnected) this.readTally(READ_AGAIN)
      }
    }, wait)
  }

  tap(form, queue) {
    const { elements } = form
    const choice = elements.fish_id
    // By both clocks: the wall clock can be set back, and the page's own may
    // stop while the phone sleeps.
    const now = [performance.now(), Date.now()]
    const last = this.taps.get(choice.value)
    if (last && now.every((time, clock) => time >= last[clock] && time - last[clock] < DOUBLE_TAP)) return

    this.taps.set(choice.value, now)
    const name = choice.selectedOptions ? choice.selectedOptions[0].text : form.querySelector("button").textContent.trim()
    const item = newItem({ fishId: choice.value, fishName: name, spotId: this.spotValue, bait: elements.bait.value,
      zone: elements.caught_at_zone?.value })
    this.mine.add(item.uuid)
    this.idle = ""
    if (queue.add(item)) {
      sender.take(item)
      this.renderLater()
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
    // Nothing saved since the page opened: the tally names the time of the
    // newest catch from before, if any.
    const savedAt = saved?.caught_at ?? this.undoButton.dataset.saved
    if (waiting && !(savedAt > waiting.caught_at)) {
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

  // When every fish on the phone now is old enough to count as waiting. Each
  // tap has its own, or quick taps would put off the line of the first.
  renderLater() {
    this.redraws.push(setTimeout(this.render, WAITING_AFTER + 50))
  }

  say(alert) {
    this.alert = alert
    this.render()
  }

  render() {
    const queue = currentQueue()
    const { waiting, ...rest } = sortOut(queue, sender)
    const line = this.alert || biteLine({ ...rest, waiting: waiting.filter((item) => this.countsAsWaiting(item)) }) || this.idle
    // A live region: written only when it changes.
    if (this.statusTarget.textContent !== line) this.statusTarget.textContent = line

    // With the flag switched off under an open page, the tally that comes back
    // has Undo only when there is a catch to undo, and does not say so.
    const button = this.undoButton
    if (!button) return
    const something = button.dataset.saved !== "" || this.saved.length || (queue && this.sessionWaiting(queue).length)
    button.disabled = this.undoing || !something
  }

  // Not a fish whose first attempt is still on its way.
  countsAsWaiting(item) {
    return sender.offline || item.error !== null || fromForm(item)
      || Date.now() - Date.parse(item.caught_at) >= WAITING_AFTER
  }

  sessionWaiting(queue) {
    return queue.waiting().filter((item) => this.inSession(item))
  }

  // Tapped here, or on this session's page before it was reloaded. Never a form
  // catch: Undo by UUID removes only what bite mode logged.
  inSession(item) {
    return this.mine.has(item.uuid)
      || (!fromForm(item) && item.spot_id === this.spotValue && Date.parse(item.caught_at) >= Number(this.sinceValue) * 1000)
  }
}

const inTally = (form) => form.closest("#bite_tally") !== null
