import { Controller } from "@hotwired/stimulus"

// Reveals the "share with anglers" checkbox list only when a spot's visibility
// is set to "shared". Mirrors the lightweight pattern used by spot-search.
export default class extends Controller {
  static targets = ["select", "shareList"]

  connect() {
    this.toggle()
  }

  toggle() {
    const shared = this.selectTarget.value === "shared"
    this.shareListTarget.hidden = !shared
  }
}
