import { Controller } from "@hotwired/stimulus"

// Collapses the feed post composer down to a single "New post" trigger and
// expands the full form on demand, so the feed leads with content instead of an
// always-open form. Starts expanded when the server re-renders with errors so a
// failed submission stays visible. Mirrors the lightweight toggle pattern used
// by visibility_controller.
export default class extends Controller {
  static targets = ["trigger", "form", "body"]
  static values = { expanded: Boolean }

  connect() {
    this.toggle(this.expandedValue)
  }

  open() {
    this.toggle(true)
    if (this.hasBodyTarget && typeof this.bodyTarget.focus === "function") {
      this.bodyTarget.focus()
    }
  }

  close() {
    this.toggle(false)
  }

  toggle(expanded) {
    this.triggerTarget.hidden = expanded
    this.formTarget.hidden = !expanded
  }
}
