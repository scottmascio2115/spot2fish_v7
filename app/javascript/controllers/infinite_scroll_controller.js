import { Controller } from "@hotwired/stimulus"

// Auto-loads the next page of a feed when its sentinel scrolls into view, then
// lets the turbo_stream response append the items and swap in the next sentinel.
// Progressive enhancement: a plain "Load more" stream link is the no-JS
// fallback; we hide it here and drive loading from an IntersectionObserver.
export default class extends Controller {
  static values = { url: String }
  static targets = ["fallback"]

  connect() {
    this.loaded = false
    if (this.hasFallbackTarget) this.fallbackTarget.hidden = true

    this.observer = new IntersectionObserver(
      (entries) => { if (entries.some((entry) => entry.isIntersecting)) this.load() },
      { rootMargin: "400px" } // start fetching a bit before it's visible
    )
    this.observer.observe(this.element)
  }

  disconnect() {
    if (this.observer) this.observer.disconnect()
  }

  async load() {
    if (this.loaded || !this.hasUrlValue) return
    this.loaded = true
    this.observer.disconnect() // this element gets replaced by the next sentinel

    try {
      const response = await fetch(this.urlValue, {
        headers: { Accept: "text/vnd.turbo-stream.html" },
      })
      if (response.ok) {
        window.Turbo.renderStreamMessage(await response.text())
      } else {
        this.rearm()
      }
    } catch {
      this.rearm() // transient network error: allow a later scroll to retry
    }
  }

  // Re-observe so a subsequent scroll can retry, but only if we're still in the
  // DOM (a successful load removes this element and disconnects us instead).
  rearm() {
    this.loaded = false
    if (this.element.isConnected) this.observer.observe(this.element)
  }
}
