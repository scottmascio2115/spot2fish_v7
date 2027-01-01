// Catches that wait on this phone until the server confirms them (S2F-201):
// one localStorage entry per fish, never a shared list, so two tabs cannot
// overwrite each other. Which fields an entry holds is a privacy decision
// (spec/javascript/offline_queue/queue.test.js pins the list): the spot by id
// only, never its name, its coordinates or the angler's notes.
//
// A phone that refuses storage (full, private browsing) never raises an error
// here: it stores nothing, and lists nothing.
const PREFIX = "s2f:catch-queue"

// `size` and `share` are the catch form's (S2F-203,
// offline_catch_form_controller.js); a bite-mode tap has none. `zone` is the
// phone's time zone (S2F-231), left out when the page's form has none.
export function newItem({ fishId, fishName, spotId, bait, zone }) {
  return {
    uuid: uuid(), fish_id: fishId, fish_name: fishName, spot_id: spotId, bait, zone: zone || undefined, size: null,
    caught_at: new Date().toISOString(), share: null, attempted: false, undone: false, error: null,
  }
}

export const fromForm = ({ share }) => typeof share === "boolean"

// A tap's time says Z, and so does "When?" from a catch form with a zone
// (S2F-230). Without a zone it says none, and is UTC.
export const timeOf = ({ caught_at: time }) => Date.parse(time.endsWith("Z") ? time : `${time}Z`)

// crypto.randomUUID is missing on iOS before 15.4.
export function uuid() {
  return "00000000-0000-4000-8000-000000000000".replace(/0/g, () =>
    (crypto.getRandomValues(new Uint8Array(1))[0] & 15).toString(16))
}

// The queue of the angler this page is signed in as (the layout's
// <meta name="angler-id">), or null. Asked for afresh each time: a Turbo visit
// can sign in somebody else.
export function currentQueue() {
  const angler = document.querySelector('meta[name="angler-id"]')?.content
  return angler ? new Queue(angler) : null
}

export class Queue {
  constructor(angler) {
    this.angler = angler
  }

  // Whether the phone kept it.
  add(item) {
    try {
      localStorage.setItem(this.#key(item.uuid), JSON.stringify(item))
      return true
    } catch {
      return false
    }
  }

  find(uuid) {
    return read(this.#key(uuid))
  }

  // Oldest first, undone ones included.
  list() {
    const keys = readable(() => Object.keys(localStorage)) ?? []
    return keys.filter((key) => key.startsWith(this.#key(""))).map(read).filter(Boolean)
      .sort(oldestFirst)
  }

  // The fish another tab took off the phone, from the browser's `storage`
  // event, as it was last kept.
  removedElsewhere({ key, oldValue, newValue }) {
    return key?.startsWith(this.#key("")) && newValue === null ? parse(oldValue) : null
  }

  // What the angler still counts as waiting.
  waiting() {
    return this.list().filter((item) => !item.undone)
  }

  update(uuid, changes) {
    const item = this.find(uuid)
    if (item) this.add({ ...item, ...changes })
  }

  remove(uuid) {
    readable(() => localStorage.removeItem(this.#key(uuid)))
  }

  // The angler left this phone. Each fish goes with an error set, or an open
  // bite page would count it as saved.
  clear() {
    for (const { uuid, error } of this.list()) {
      this.update(uuid, { error: error ?? "cleared" })
      this.remove(uuid)
    }
  }

  // A fish that may have reached the server is taken back there too.
  undo(uuid) {
    if (this.find(uuid)?.attempted) this.update(uuid, { undone: true })
    else this.remove(uuid)
  }

  #key(uuid) {
    return `${PREFIX}:${this.angler}:${uuid}`
  }
}

export const oldestFirst = (a, b) => timeOf(a) - timeOf(b)

export const parse = (text) => readable(() => JSON.parse(text))
const read = (key) => parse(readable(() => localStorage.getItem(key)))

function readable(work) {
  try {
    return work()
  } catch {
    return null
  }
}
