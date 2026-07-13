import { Controller } from "@hotwired/stimulus"
import { submitQuickMark, showLocationError } from "./quick_mark"

// Asks the browser for the angler's location and reloads Discover scoped to
// public spots near them (?lat=&lng=). Disables the button while the browser
// prompt is open and quietly restores it if permission is denied or unavailable.
// Also powers the web side of the "Mark Spot" FAB (#mark): same browser prompt,
// but the fix is POSTed to /spots/quick to create a private spot in one tap.
export default class extends Controller {
  static values = {
    url: String,
    quickUrl: { type: String, default: "/spots/quick" },
    newSpotUrl: { type: String, default: "/spots/new" },
  }
  static targets = ["button"]

  locate(event) {
    event.preventDefault()
    // Inside the iOS shell the bridge--geolocation component owns this button
    // (native CoreLocation); stand down so the webview prompt never shows.
    if (this.nativeBridgeHandlesLocation) return
    if (!navigator.geolocation) return

    this.setBusy(true)
    navigator.geolocation.getCurrentPosition(
      (position) => this.redirect(position),
      () => this.setBusy(false)
    )
  }

  // Web "Mark Spot" one-tap create, mirroring bridge--geolocation#mark: get a
  // browser fix and POST it to /spots/quick (server creates a private spot and
  // redirects to its show page). Unlike locate, failure is explicit — the
  // angler tapped this on purpose, so offer manual entry instead of silently
  // standing down. In the iOS app the bridge component owns the shared button.
  mark(event) {
    event.preventDefault()
    if (this.nativeBridgeHandlesLocation) return

    if (!navigator.geolocation) {
      this.showMarkError("unavailable")
      return
    }

    this.setBusy(true)
    navigator.geolocation.getCurrentPosition(
      (position) => submitQuickMark(this.quickUrlValue, position.coords.latitude, position.coords.longitude),
      (error) => {
        this.setBusy(false)
        this.showMarkError(error && error.code === 1 ? "denied" : "unavailable")
      }
    )
    // Button stays busy through the POST + navigation on success.
  }

  // Same dialog as the app's, minus "Open Settings" (no browser equivalent —
  // location permission lives in the site settings UI, which we can't open).
  showMarkError(status) {
    const message =
      status === "denied"
        ? "Spot2fish can't access your location. Allow location access for this site in your browser, or enter the spot manually."
        : "Couldn't get your location — your device may have no signal or location turned off. Try again, or enter the spot manually."

    showLocationError(message, { newSpotUrl: this.newSpotUrlValue })
  }

  redirect(position) {
    const url = new URL(this.urlValue, window.location.origin)
    url.searchParams.set("lat", position.coords.latitude)
    url.searchParams.set("lng", position.coords.longitude)
    window.location.assign(url)
  }

  setBusy(busy) {
    if (!this.hasButtonTarget) return
    this.buttonTarget.disabled = busy
    this.buttonTarget.setAttribute("aria-busy", busy)
  }

  get nativeBridgeHandlesLocation() {
    return /bridge-components: \[[^\]]*\bgeolocation\b/.test(navigator.userAgent)
  }
}
