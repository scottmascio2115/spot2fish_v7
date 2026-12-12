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
      // The trigger that had focus is now hidden. If the field could not take
      // focus yet (its component had not rendered while the form was hidden),
      // try once more after the next frame, or a keyboard user is dropped back
      // at the top of the page.
      requestAnimationFrame(() => {
        if (this.hasBodyTarget && !this.formTarget.hidden && !this.bodyTarget.matches(":focus-within")) {
          this.bodyTarget.focus()
        }
      })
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
