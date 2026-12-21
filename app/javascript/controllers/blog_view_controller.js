import { Controller } from "@hotwired/stimulus"

// Counts a blog page view (BlogPageView): once the page is on screen it posts
// an empty beacon to `url`. The server counts each visitor once a day and
// skips bots and admins, so a repeat send (back button, Turbo restore) is
// harmless. Turbo's cached preview of a page doesn't send one.
export default class extends Controller {
  static values = { url: String }

  connect() {
    if (!this.urlValue || document.documentElement.hasAttribute("data-turbo-preview")) return

    if (navigator.sendBeacon && navigator.sendBeacon(this.urlValue)) return

    fetch(this.urlValue, { method: "POST", keepalive: true, credentials: "same-origin" }).catch(() => {})
  }
}
