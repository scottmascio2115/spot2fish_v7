import { currentQueue } from "./queue"
import { catches } from "./reasons"

// Signing out takes the angler's waiting catches off the phone, so it asks
// first (S2F-202). Deleting the account does too, after the question it has
// always asked, which says nothing of these catches. A session that expires by
// itself is neither: those catches stay.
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
    const path = deletes(target)
    if (!queue || !success || ![SIGN_OUT, "/users"].includes(path)) return

    // A refusal is a redirect as well, so Turbo calls it a success. The page
    // must name no angler. After a sign-out that will do, also when the session
    // had expired: they agreed to lose the catches. A deletion must have
    // happened too: only then does the page's notice say so
    // (layouts/_flash_messages). Read as a document, never as text: anglers can
    // write any words that text holds.
    const html = await fetchResponse.responseHTML
    if (!html) return
    const page = new DOMParser().parseFromString(html, "text/html")
    if (!page.querySelector("meta[name=angler-id]") && (path === SIGN_OUT || page.querySelector("[data-account-deleted]"))) queue.clear()
  })
}
