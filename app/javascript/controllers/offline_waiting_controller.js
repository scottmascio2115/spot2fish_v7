import { Controller } from "@hotwired/stimulus"
import { currentQueue } from "../offline_queue/queue"
import { catches, caughtAt, couldNotSend, sortOut } from "../offline_queue/reasons"
import { sender } from "../offline_queue/sender"

// The logbook's card for the catches still on this phone (S2F-202), whatever
// the flag: how many, which, what to do about them, and Remove for one the
// server refused. Hidden when there is nothing to say (catches/_waiting).
export default class extends Controller {
  static targets = ["title", "advice", "list", "row"]

  connect() {
    this.sent = 0 // since the page was opened, whichever tab sent them
    sender.page = this
    window.addEventListener("storage", this.elsewhere)
    this.changed()
  }

  disconnect() {
    window.removeEventListener("storage", this.elsewhere)
    if (sender.page === this) sender.page = null
  }

  // The sender's page, like offline_bite_controller.
  confirmed({ undone }) {
    if (!undone) this.sent += 1
  }

  changed() {
    const { waiting, refused, advice } = sortOut(currentQueue(), sender)
    const title = [
      waiting.length && `${catches(waiting.length)} waiting`,
      refused.length && `${refused.length} couldn't send`,
      this.sent && `${this.sent} sent`,
    ].filter(Boolean).join(". ")
    this.titleTarget.textContent = title
    this.element.hidden = !title
    this.adviceTarget.textContent = waiting.length ? advice || "They're sent when you have signal."
      : this.sent ? "Refresh to see them in your logbook." : ""

    // Replaced only when it differs, or the focus would leave a button.
    const list = this.listTarget.cloneNode()
    list.append(...[...waiting, ...refused].map((item) => this.row(item)))
    if (!list.isEqualNode(this.listTarget)) this.listTarget.replaceWith(list)
  }

  // Its error stays set, so an open bite page does not count it as saved.
  remove({ params: { uuid } }) {
    if (!confirm("Remove this catch from this phone? It isn't in your logbook.")) return

    currentQueue()?.remove(uuid)
    this.changed()
    if (this.element.hidden) this.dispatch("empty")
    else this.titleTarget.focus()
  }

  // private

  // Another tab took a catch off the phone: sent, unless it says otherwise.
  elsewhere = (event) => {
    const item = currentQueue()?.removedElsewhere(event)
    if (item?.attempted && !item.error) this.confirmed(item)
    this.changed()
  }

  row(item) {
    const row = this.rowTarget.content.firstElementChild.cloneNode(true)
    const slot = (name) => row.querySelector(`[data-slot=${name}]`)
    slot("species").textContent = item.fish_name
    slot("time").textContent = caughtAt(item)
    slot("reason").textContent = couldNotSend(item) ?? ""
    slot("remove").dataset.offlineWaitingUuidParam = item.uuid
    if (item.error !== "too_old") slot("form").remove()
    if (!couldNotSend(item)) slot("actions").remove()
    return row
  }
}
