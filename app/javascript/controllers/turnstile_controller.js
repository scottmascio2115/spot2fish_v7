import { Controller } from "@hotwired/stimulus"

// Explicitly renders a Cloudflare Turnstile widget. Using explicit render (rather
// than Turnstile's implicit auto-scan) means the widget also renders when the
// element is inserted via Turbo — e.g. the guest Skipper form is replaced after
// every question, each time needing a fresh token.
export default class extends Controller {
  static values = { sitekey: String }

  connect() {
    if (!this.hasSitekeyValue) return
    this.render()
  }

  render() {
    // api.js loads async; retry until the global is available.
    if (window.turnstile) {
      this.widgetId = window.turnstile.render(this.element, { sitekey: this.sitekeyValue })
    } else {
      this.retry = setTimeout(() => this.render(), 200)
    }
  }

  disconnect() {
    if (this.retry) clearTimeout(this.retry)
    if (this.widgetId && window.turnstile) window.turnstile.remove(this.widgetId)
  }
}
