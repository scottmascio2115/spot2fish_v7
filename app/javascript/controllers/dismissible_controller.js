import { Controller } from "@hotwired/stimulus"

// Removes its element when a button inside it calls `close`
// (data-action="dismissible#close"). Purely client-side: nothing is requested
// or stored, so the element comes back only if the server renders it again.
//
// Optional `data-dismissible-focus-target-value="<CSS selector>"` (S2F-047):
// after the removal, focus moves to the first match in the document, so a
// keyboard or screen-reader user is not dropped back on <body> with the
// removed button. A target that cannot take focus gets tabindex="-1" (an
// existing tabindex is kept). No value, or no match: it only removes.
// Focus does not scroll: the target is where the removed element was, so it is
// already in view, and scrolling it to the top hid it under the sticky app bar.
export default class extends Controller {
  static values = { focusTarget: String }

  close() {
    this.element.remove()
    this.focusAfterClose()
  }

  focusAfterClose() {
    if (!this.focusTargetValue) return

    const target = document.querySelector(this.focusTargetValue)
    if (!target) return

    if (!target.hasAttribute("tabindex")) target.setAttribute("tabindex", "-1")
    target.focus({ preventScroll: true })
  }
}
