import { Controller } from "@hotwired/stimulus"

// Counts a view of a blog page or /agentic-flow (BlogPageView): once the
// page is on screen it posts an empty beacon to `url`. The server counts each visitor once a day and
// skips bots and admins, so a repeat send (back button, Turbo restore) is
// harmless. Turbo's cached preview of a page doesn't send one, and neither does
// a browser driven by automation (navigator.webdriver: Playwright, Selenium),
// which is a bot, not a reader. That also keeps the read-only production smoke
// suite (e2e/guard.ts) from posting.
export default class extends Controller {
  static values = { url: String }

  connect() {
    if (!this.urlValue || navigator.webdriver) return
    if (document.documentElement.hasAttribute("data-turbo-preview")) return

    if (navigator.sendBeacon && navigator.sendBeacon(this.urlValue)) return

    fetch(this.urlValue, { method: "POST", keepalive: true, credentials: "same-origin" }).catch(() => {})
  }
}
