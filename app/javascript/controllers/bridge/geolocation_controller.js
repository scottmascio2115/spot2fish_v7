import { BridgeComponent } from "@hotwired/hotwire-native-bridge"
import { setCoordinate } from "./coordinate_fields"
import { submitQuickMark, showLocationError } from "../quick_mark"

// Native replacement for geolocation_controller: asks the iOS shell for the
// device location (CoreLocation) instead of the WKWebView geolocation prompt.
// Only loads inside the app (BridgeComponent.shouldLoad checks the UA), where
// it shares the button with the web controller — the web controller stands
// down when it sees this component advertised.
export default class extends BridgeComponent {
  static component = "geolocation"
  static values = {
    url: String,
    quickUrl: { type: String, default: "/spots/quick" },
    newSpotUrl: { type: String, default: "/spots/new" },
  }
  static targets = ["button", "lat", "long"]

  locate(event) {
    event.preventDefault()
    this.setBusy(true)
    this.send("request", {}, (message) => {
      const { latitude, longitude } = message.data
      if (latitude == null || longitude == null) {
        this.setBusy(false)
        return
      }
      this.redirect(latitude, longitude)
    })
  }

  // Spot-form variant: instead of navigating, write the device location into the
  // form's readonly lat/long fields (shared with bridge--map-picker).
  fill(event) {
    event.preventDefault()
    this.setBusy(true)
    this.send("request", {}, (message) => {
      this.setBusy(false)
      const { latitude, longitude } = message.data
      if (latitude == null || longitude == null) return
      this.writeCoordinates(latitude, longitude)
    })
  }

  writeCoordinates(latitude, longitude) {
    if (!this.hasLatTarget || !this.hasLongTarget) return
    setCoordinate(this.latTarget, latitude)
    setCoordinate(this.longTarget, longitude)
  }

  // App-only "Mark Spot" one-tap create: ask the shell for a fix, then POST it
  // to /spots/quick so the server creates a private spot and redirects to its
  // show page (the shell follows). Unlike locate/fill, mark reads the reply's
  // `status` so it can show an explicit choice on failure instead of silently
  // standing down — the angler tapped this on purpose.
  mark(event) {
    event.preventDefault()
    this.setBusy(true)
    this.send("request", {}, (message) => {
      const { status, latitude, longitude } = message.data
      if (status === "ok" && latitude != null && longitude != null) {
        this.submitQuickMark(latitude, longitude)
      } else {
        this.setBusy(false)
        this.showLocationError(status === "denied" ? "denied" : "unavailable")
      }
    })
    // Button stays busy through the POST + navigation, like locate's redirect.
  }

  submitQuickMark(latitude, longitude) {
    submitQuickMark(this.quickUrlValue, latitude, longitude)
  }

  // Explicit, non-blocking failure: never auto-redirect, never silently no-op.
  // Copy differs by reason; both offer manual entry, an iOS Settings deep-link
  // ("Open Settings" asks the shell), and dismiss. Dialog built by quick_mark.js.
  showLocationError(status) {
    const message =
      status === "denied"
        ? "Spot2fish can't access your location. Enable location access in Settings to mark spots here, or enter the spot manually."
        : "Couldn't get your location — Location Services may be off, or there's no signal. Turn on Location Services in Settings, or enter the spot manually."

    this.locationDialog = showLocationError(message, {
      newSpotUrl: this.newSpotUrlValue,
      onOpenSettings: () => this.openSettings(),
    })
  }

  openSettings() {
    // The shell's GeolocationComponent handles this event by deep-linking to
    // Spot2fish's iOS Settings page (UIApplication.openSettingsURLString). On
    // the web (no bridge) it's a harmless no-op; the "Enter it manually" choice
    // is the fallback there.
    this.send("openSettings", {}, () => {})
  }

  redirect(latitude, longitude) {
    const url = new URL(this.urlValue, window.location.origin)
    url.searchParams.set("lat", latitude)
    url.searchParams.set("lng", longitude)
    window.location.assign(url)
  }

  setBusy(busy) {
    if (!this.hasButtonTarget) return
    this.buttonTarget.disabled = busy
    this.buttonTarget.setAttribute("aria-busy", busy)
  }
}
