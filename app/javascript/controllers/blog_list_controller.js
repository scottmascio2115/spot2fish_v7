import { Controller } from "@hotwired/stimulus"

// Wraps the /blog post list, a Turbo frame that tags, search and sort swap.
// Swapping it removes the control the reader just used, so this puts the
// keyboard focus back, reads the new result out from a status line that
// outlives the swap, and makes Turbo note the scroll position: Turbo only
// saves it on a scroll event, and without one Back lands at the top.
export default class extends Controller {
  static targets = ["status"]

  connect() {
    this.element.addEventListener("turbo:before-frame-render", this.remember)
    this.element.addEventListener("turbo:frame-load", this.restore)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-frame-render", this.remember)
    this.element.removeEventListener("turbo:frame-load", this.restore)
  }

  // A tag or sort link comes back as the current one of its group. After a
  // search the heading above the results takes the focus, not the search box,
  // which would open a phone's keyboard over them.
  remember = () => {
    const focused = document.activeElement
    if (!this.element.contains(focused)) return

    const group = focused.closest("nav[aria-label]")
    this.focusNext = group ? `nav[aria-label="${group.getAttribute("aria-label")}"] [aria-current]` : "#posts"
  }

  restore = () => {
    if (this.focusNext) this.element.querySelector(this.focusNext)?.focus({ preventScroll: true })
    this.focusNext = null

    const result = this.element.querySelector("[data-blog-list-result]")
    if (result) this.statusTarget.textContent = result.dataset.blogListResult

    requestAnimationFrame(() => window.dispatchEvent(new Event("scroll")))
  }
}
