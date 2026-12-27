import { Controller } from "@hotwired/stimulus"

// What the link shows (CatchShare: no account needed, a private spot never named).
const LINK_NOTE = "Anyone with the link can see this catch. Private spots stay secret."
const COPIED = `Link copied. ${LINK_NOTE}`

// The Share button on an angler's own public catch (S2F-162). Hands the link to
// the browser's share sheet; without one it copies the link, and if that fails
// too it shows the link in a read-only field, selected. Each way ends with what
// the link shows (S2F-175). Nothing is sent to the server.
export default class extends Controller {
  static targets = ["status", "field"]
  static values = { title: String, url: String }

  // A page Turbo restores from its cache still says what the last tap said.
  connect() {
    this.reset()
  }

  async share() {
    this.reset()
    if (await this.openSheet()) return

    try {
      await navigator.clipboard.writeText(this.urlValue)
      this.statusTarget.textContent = COPIED
    } catch {
      this.showLink()
    }
  }

  // Whether the sheet took over. Closing it (AbortError) is an answer too; any
  // other refusal falls through to copying. The note is set first, with nothing
  // awaited in between: a browser opens the sheet only straight from a tap.
  async openSheet() {
    if (!navigator.share) return false

    this.statusTarget.textContent = LINK_NOTE
    try {
      await navigator.share({ title: this.titleValue, url: this.urlValue })
      return true
    } catch (error) {
      if (error.name === "AbortError") return true

      this.reset()
      return false
    }
  }

  showLink() {
    this.statusTarget.textContent = LINK_NOTE
    this.fieldTarget.value = this.urlValue
    this.fieldTarget.hidden = false
    this.fieldTarget.focus()
    this.fieldTarget.select()
  }

  reset() {
    this.statusTarget.textContent = ""
    this.fieldTarget.hidden = true
  }
}
