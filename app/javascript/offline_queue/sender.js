import { currentQueue, fromForm, parse } from "./queue"
import { couldNotSend } from "./reasons"

// Sends the catches waiting on this phone (queue.js), on every signed-in page
// and whatever the flag, so turning bite mode's queue off strands no fish.
// With nothing waiting it sends no request and starts no timer.
//
// One at a time, oldest first: on a page load, when the signal returns, when
// the page is looked at again, after a tap, and every 30 seconds while
// something waits. A fish leaves the phone only when the answer is JSON that
// names its UUID as saved (app/controllers/concerns/client_catch_answers.rb);
// sending it twice logs it once.
export const WAITING_AFTER = 2_000 // ms without an answer before a fish counts as waiting
const GIVE_UP_AFTER = 15_000
const RETRY_EVERY = 30_000
const LOCK_PATIENCE = 20_000
// Errors a fish may meet before the timer and the taps leave it alone; a page
// load, the signal returning or a look at the page asks again.
const MAX_ERRORS = 3

export class Sender {
  // The bite page on screen, if any: { spotId, since, confirmed(item, answer), changed() }.
  page = null
  // The last attempt got no answer.
  noSignal = false

  get offline() { return !navigator.onLine || this.noSignal }

  #errors = new Map()
  #tappedOffline = new Set()
  #sending = null
  #again = false
  #timer = null

  start() {
    const wake = () => this.wake()
    document.addEventListener("turbo:load", wake)
    window.addEventListener("online", wake)
    document.addEventListener("visibilitychange", () => {
      if (document.visibilityState === "visible") wake()
      else clearTimeout(this.#timer)
    })
  }

  // Asks for every waiting fish again, also those the server had trouble with.
  wake() {
    this.#errors.clear()
    return this.send()
  }

  // A fish tapped just now and already in the queue.
  take(item) {
    if (!navigator.onLine) this.#tappedOffline.add(item.uuid)
    return this.send()
  }

  async send() {
    if (!this.#due().length) return
    this.#again = true
    this.#sending ??= this.#sendAll().finally(() => {
      this.#sending = null
      this.#schedule()
    })
    await this.#sending
  }

  // One attempt, for a fish in the queue or one the phone refused to keep.
  // `kind` is confirmed, refused (`code`), unclear (`code`) or lost.
  async deliver(item, angler) {
    const patience = new AbortController()
    const timer = setTimeout(() => patience.abort(), GIVE_UP_AFTER)
    let status, text
    try {
      const response = await fetch(item.undone ? "/catches/bite/last" : fromForm(item) ? "/catches" : "/catches/bite", {
        method: item.undone ? "DELETE" : "POST",
        body: JSON.stringify(this.#body(item, angler)),
        headers: {
          Accept: "application/json",
          "Content-Type": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content ?? "",
        },
        redirect: "manual",
        signal: patience.signal,
      })
      status = response.status
      text = await response.text()
    } catch {
      return { kind: "lost" }
    } finally {
      clearTimeout(timer)
    }
    return understand(item, status, text)
  }

  // As BiteModeController reads it, or CatchesController for a form catch, which
  // the form tried to save before.
  #body(item, angler) {
    const { fish_id, spot_id, bait, caught_at, zone: caught_at_zone } = item // no zone, no field
    const body = { client_uuid: item.uuid, angler_id: angler }
    if (fromForm(item)) return { ...body, late: 1, catch: { fish_id, spot_id, bait_used: bait, ...item.size, caught_at, caught_at_zone, public: item.share } }

    body.spot_id = spot_id
    if (item.spot_id === this.page?.spotId) body.since = this.page.since
    if (item.undone) return body

    Object.assign(body, { fish_id, bait, caught_at, caught_at_zone })
    if (this.#late(item)) body.late = 1
    return body
  }

  // The fish waited: this is not its first attempt, there was no signal when
  // it was tapped, or it was kept for longer than a tap takes to send.
  #late(item) {
    return item.attempted || this.#tappedOffline.has(item.uuid)
      || Date.now() - Date.parse(item.caught_at) > WAITING_AFTER
  }

  // Not a fish refused for good, unless it is to be taken back.
  #due() {
    const items = currentQueue()?.list() ?? []
    return items.filter((item) => (this.#errors.get(item.uuid) ?? 0) < MAX_ERRORS && (item.undone || !couldNotSend(item)))
  }

  // Again when something was tapped, undone or woken up meanwhile.
  async #sendAll() {
    while (this.#again) {
      this.#again = false
      await takingTurns(() => this.#pass())
      this.page?.changed()
    }
  }

  async #pass() {
    for (const { uuid } of this.#due()) {
      const queue = currentQueue()
      const item = queue?.find(uuid)
      if (!item) continue // sent or undone in another tab, or another angler signed in
      if (!navigator.onLine) return

      queue.update(uuid, { attempted: true })
      const answer = await this.deliver(item, queue.angler)
      this.noSignal = answer.kind === "lost"
      if (this.noSignal) return
      if (answer.kind === "confirmed") this.#confirmed(queue, item, answer.body)
      else if (this.#failed(queue, item, answer)) return
      this.page?.changed()
    }
  }

  #confirmed(queue, item, body) {
    // Undone while the answer was on its way: the next round takes it back.
    if (!item.undone && queue.find(item.uuid)?.undone) {
      this.#again = true
      return
    }
    // A bite page in another tab reads from what is removed how it went: with
    // an error it was not saved.
    queue.update(item.uuid, { error: null })
    queue.remove(item.uuid)
    // The answer shows that angler's catches: not for whoever signed in since.
    if (currentQueue()?.angler === queue.angler) this.page?.confirmed(item, body)
  }

  // Whether to stop here. A refused fish makes room for the next one. An
  // answer that says nothing about the fish (a 500, a sign-in page) ends the
  // pass, but only the first time, so one bad fish cannot hold up the others.
  #failed(queue, item, { kind, code }) {
    const refused = kind === "refused"
    this.#errors.set(item.uuid, refused ? MAX_ERRORS : (this.#errors.get(item.uuid) ?? 0) + 1)
    queue.update(item.uuid, { error: code })
    return !refused && !item.error
  }

  #schedule() {
    clearTimeout(this.#timer)
    if (document.visibilityState !== "visible" || !this.#due().length) return
    this.#timer = setTimeout(() => this.send(), RETRY_EVERY)
  }
}

function understand(item, status, text) {
  const body = parse(text)
  if (status === 429) return { kind: "lost" }
  if (body?.client_uuid === item.uuid) {
    const done = item.undone ? ["removed"] : ["saved", "already_saved"]
    if (status === 200 && done.includes(body.result)) return { kind: "confirmed", body }
    if (status >= 400 && status < 500 && /^[a-z_]+$/.test(body.error)) return { kind: "refused", code: body.error }
  }
  return { kind: "unclear", code: `http_${status}` }
}

// One tab sends at a time where the browser can arrange it. A tab the phone
// froze may never let go, so waiting has an end; the server logs a UUID once
// whoever sends it.
async function takingTurns(work) {
  if (!navigator.locks) return work()

  const patience = new AbortController()
  const timer = setTimeout(() => patience.abort(), LOCK_PATIENCE)
  let mine = false
  try {
    await navigator.locks.request("s2f:catch-queue", { signal: patience.signal }, () => {
      mine = true
      clearTimeout(timer)
      return work()
    })
  } catch (error) {
    if (mine) throw error
    await work()
  }
}

export const sender = new Sender()
