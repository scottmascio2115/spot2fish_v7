import { currentQueue } from "./queue"
import { catches } from "./reasons"

// Signing out takes the angler's waiting catches off the phone, so it asks
// first (S2F-202). Deleting the account does too, after the question it has
// always asked. An expired session is neither: those catches stay.
const SIGN_OUT = "/users/sign_out"

// Where a form that sends DELETE goes (menu/show, devise/registrations/edit).
const deletes = (form) => form.querySelector("[name=_method][value=delete]") && new URL(form.action).pathname

export function guardSignOut() {
  // Before Turbo sees the submit.
  document.addEventListener("submit", (event) => {
    const count = currentQueue()?.waiting().length
    if (!count || deletes(event.target) !== SIGN_OUT) return

    const [have, them] = count === 1 ? ["hasn't", "it"] : ["haven't", "them"]
    if (!confirm(`${catches(count)} ${have} been sent yet. Sign out and lose ${them}?`)) event.preventDefault()
  }, true)

  document.addEventListener("turbo:submit-end", async ({ target, detail: { success, fetchResponse } }) => {
    const queue = currentQueue()
    if (!queue || !success || ![SIGN_OUT, "/users"].includes(deletes(target))) return

    // A stale page's request is redirected too, to a page of an angler who is
    // still signed in: only a page that names nobody says they left.
    const page = await fetchResponse.responseHTML
    if (page && !page.includes('name="angler-id"')) queue.clear()
  })
}
