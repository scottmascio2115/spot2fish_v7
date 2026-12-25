import { describe, it, expect, beforeAll, beforeEach, afterEach, vi } from "vitest"
import { currentQueue, newItem } from "../../../app/javascript/offline_queue/queue.js"
import { guardSignOut } from "../../../app/javascript/offline_queue/sign_out.js"
import { ANGLER, inAnotherTab, signedIn } from "./support.js"

// A form as button_to draws it.
const form = (id, action, method) => `
  <form id="${id}" class="button_to" method="post" action="${action}">
    ${method ? `<input type="hidden" name="_method" value="${method}">` : ""}<button>Go</button></form>`
const SIGNED_OUT = "<html><head></head><body>Welcome</body></html>"
const DELETED = '<html><body><div data-account-deleted role="status">Bye!</div></body></html>'
const STILL_SIGNED_IN = `<html><head><meta name="angler-id" content="${ANGLER}"></head></html>`

describe("signing out with catches waiting", () => {
  let queue, submitted
  // What Turbo sees: only a submit nobody stopped.
  const turbo = (event) => { if (!event.defaultPrevented) submitted.push(event.target.id); event.preventDefault() }
  const press = (id) => document.querySelector(`#${id} button`).click()
  const keep = (changes = {}) => {
    const item = { ...newItem({ fishId: "1", fishName: "Bluegill", spotId: "3", bait: "" }), ...changes }
    queue.add(item)
    return item
  }
  const answered = async (id, success, html) => {
    const detail = { success, fetchResponse: success === undefined ? undefined : { responseHTML: Promise.resolve(html) } }
    document.getElementById(id).dispatchEvent(new CustomEvent("turbo:submit-end", { bubbles: true, detail }))
    await new Promise((resolve) => setTimeout(resolve))
  }
  const answer = (value) => vi.spyOn(window, "confirm").mockReturnValue(value)

  beforeAll(guardSignOut)

  beforeEach(() => {
    localStorage.clear()
    signedIn()
    document.body.innerHTML = form("out", "/users/sign_out", "delete") + form("gone", "/users", "delete")
      + form("account", "/users", "put") + form("join", "/users") + form("spot", "/spots/3", "delete")
    queue = currentQueue()
    submitted = []
    document.addEventListener("submit", turbo)
  })

  afterEach(() => {
    document.removeEventListener("submit", turbo)
    vi.restoreAllMocks()
    localStorage.clear()
    document.head.innerHTML = ""
    document.body.innerHTML = ""
  })

  it("asks first, with the count; cancel does not sign out", () => {
    const confirm = answer(false)
    keep()
    press("out")
    expect(confirm).toHaveBeenLastCalledWith("1 catch hasn't been sent yet. Sign out and lose it?")
    keep({ error: "spot_gone" }) // couldn't send: lost as well
    keep({ attempted: true, undone: true }) // taken back: nothing to lose
    press("out")
    expect(confirm).toHaveBeenLastCalledWith("2 catches haven't been sent yet. Sign out and lose them?")
    expect(submitted).toEqual([])
    expect(queue.list()).toHaveLength(3)

    confirm.mockReturnValue(true)
    press("out")
    expect(submitted).toEqual(["out"])
    expect(queue.list()).toHaveLength(3) // not before the server's answer
  })

  it("asks nothing with nothing waiting, when nobody is signed in, or of any other form", () => {
    const confirm = answer(false)
    press("out")
    keep()
    for (const id of ["gone", "account", "join", "spot"]) press(id)
    signedIn(null)
    press("out")
    expect(confirm).not.toHaveBeenCalled()
    expect(submitted).toEqual(["out", "gone", "account", "join", "spot", "out"])
  })

  it("clears only after the sign-out succeeded", async () => {
    keep()
    keep({ attempted: true, undone: true })
    localStorage.setItem("s2f:catch-queue:70:abc", JSON.stringify({ uuid: "abc" }))

    await answered("out", undefined) // no signal: Turbo has no answer
    await answered("out", false, SIGNED_OUT) // a server error
    await answered("out", true, STILL_SIGNED_IN) // a stale page: sent on to the feed, still signed in
    await answered("out", true, undefined) // not a page
    expect(queue.list()).toHaveLength(2)

    await answered("out", true, SIGNED_OUT)
    expect(queue.list()).toEqual([])
    expect(Object.keys(localStorage)).toEqual(["s2f:catch-queue:70:abc"])
  })

  it("clears after account deletion", async () => {
    keep()
    await answered("gone", false, DELETED)
    await answered("gone", undefined)
    await answered("gone", true, undefined)
    expect(queue.list()).toHaveLength(1)
    await answered("gone", true, DELETED)
    expect(queue.list()).toEqual([])
  })

  // Both pages name no angler, yet the account is still there.
  it.each([
    ["the session had expired", '<html><body><div role="alert">Your session expired. Please sign in again to continue.</div></body></html>'],
    ["the terms were not agreed", '<html><body><div role="alert">Please agree to terms and conditions.</div></body></html>'],
    ["the page was stale", STILL_SIGNED_IN],
    ["an angler wrote the marker's name", "<html><body><p>data-account-deleted</p></body></html>"],
    ["an angler wrote the notice itself",
      "<html><body><p>&lt;div role=&quot;status&quot; data-account-deleted&gt;Bye!&lt;/div&gt;</p></body></html>"],
    ["the page names an angler, whatever else it holds", STILL_SIGNED_IN.replace("</html>", "<body><div data-account-deleted></div></body></html>")],
  ])("keeps them when nothing was deleted: %s", async (_name, page) => {
    keep()
    await answered("gone", true, page)
    expect(queue.list()).toHaveLength(1)
  })

  it("a sign-out on an expired session clears: the angler was asked", async () => {
    keep()
    await answered("out", true, '<html><body><div role="alert">Your session expired.</div></body></html>')
    expect(queue.list()).toEqual([])
  })

  it("never clears for another form or with nobody signed in", async () => {
    keep()
    for (const id of ["account", "join", "spot"]) await answered(id, true, SIGNED_OUT)
    signedIn(null)
    await answered("out", true, SIGNED_OUT)
    expect(queue.list()).toHaveLength(1)
  })

  // An open bite page counts a fish that leaves with neither as saved.
  it("each fish leaves the phone with its error or undone set", async () => {
    const left = []
    const note = ({ oldValue, newValue }) => { if (newValue === null) left.push(JSON.parse(oldValue)) }
    window.addEventListener("storage", note)
    const uuids = [keep({ attempted: true }), keep({ error: "too_old" }), keep({ undone: true })].map(({ uuid }) => uuid)
    await inAnotherTab(() => answered("out", true, SIGNED_OUT))
    window.removeEventListener("storage", note)

    expect(left.map(({ uuid }) => uuid).sort()).toEqual(uuids.sort())
    expect(left.every(({ error, undone }) => error || undone)).toBe(true)
    expect(left.filter(({ error }) => error === "too_old")).toHaveLength(1)
  })
})
