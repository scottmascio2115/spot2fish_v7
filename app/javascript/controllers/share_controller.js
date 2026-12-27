import { Controller } from "@hotwired/stimulus"

// The Share button on an angler's own public catch (S2F-162). Hands the link to
// the browser's share sheet; without one it copies the link, and if that fails
// too it shows the link in a read-only field, selected. Nothing is sent to the
// server.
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
      this.statusTarget.textContent = "Link copied"
    } catch {
      this.showLink()
    }
  }

  // Whether the sheet took over. Closing it (AbortError) is an answer too; any
  // other refusal falls through to copying.
  async openSheet() {
    if (!navigator.share) return false

    try {
      await navigator.share({ title: this.titleValue, url: this.urlValue })
      return true
    } catch (error) {
      return error.name === "AbortError"
    }
  }

  showLink() {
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
