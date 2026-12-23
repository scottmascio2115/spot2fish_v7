import { vi } from "vitest"

// What the offline queue specs share: a signed-in page and a fake server.
export const ANGLER = "7"
export const KEY = `s2f:catch-queue:${ANGLER}:`

export function signedIn(id = ANGLER) {
  document.head.innerHTML = `<meta name="csrf-token" content="token-1">${id ? `<meta name="angler-id" content="${id}">` : ""}`
}

export function online(value) {
  vi.spyOn(navigator, "onLine", "get").mockReturnValue(value)
}

export const reply = (status, body) => ({
  ok: status >= 200 && status < 300,
  status,
  text: async () => (typeof body === "string" ? body : JSON.stringify(body)),
})

// A server that saves and removes by UUID. `next` queues special answers: a
// function of the request, returning a reply (or throwing, for no signal).
export function fakeServer() {
  const server = { calls: [], logbook: new Map(), next: [] }
  server.answer = ({ method, body }) => {
    const { client_uuid } = body
    if (method === "DELETE") {
      server.logbook.delete(client_uuid)
      return reply(200, { client_uuid, result: "removed" })
    }
    const result = server.logbook.has(client_uuid) ? "already_saved" : "saved"
    if (result === "saved") server.logbook.set(client_uuid, body)
    return reply(200, { client_uuid, result })
  }
  server.fetch = vi.fn(async (url, options = {}) => {
    const call = { url, method: options.method ?? "GET", body: JSON.parse(options.body ?? "null"), options }
    server.calls.push(call)
    return (server.next.shift() ?? server.answer)(call)
  })
  vi.stubGlobal("fetch", server.fetch)
  return server
}

export const noSignal = () => { throw new TypeError("Failed to fetch") }

// What another tab does to the queue. A browser tells every tab but that one,
// with the value before and after; jsdom has one tab, so this tells it.
export async function inAnotherTab(work) {
  const { setItem, removeItem } = Storage.prototype
  const told = (change) => function (key, value = null) {
    const oldValue = this.getItem(key)
    change.call(this, key, value)
    window.dispatchEvent(new StorageEvent("storage", { key, oldValue, newValue: value }))
  }
  const spies = [vi.spyOn(Storage.prototype, "setItem").mockImplementation(told(setItem)),
    vi.spyOn(Storage.prototype, "removeItem").mockImplementation(told(removeItem))]
  try {
    return await work()
  } finally {
    spies.forEach((spy) => spy.mockRestore())
  }
}
