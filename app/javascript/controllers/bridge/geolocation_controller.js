import { BridgeComponent } from "@hotwired/hotwire-native-bridge"
import { setCoordinate } from "./coordinate_fields"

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

  // Build and submit a real form so Turbo/Hotwire Native intercepts it and
  // follows the server's redirect (a fetch would swallow the navigation).
  submitQuickMark(latitude, longitude) {
    const form = document.createElement("form")
    form.method = "post"
    form.action = this.quickUrlValue
    form.hidden = true
    form.append(
      this.hiddenInput("authenticity_token", this.csrfToken),
      this.hiddenInput("lat", latitude),
      this.hiddenInput("long", longitude)
    )
    document.body.appendChild(form)
    form.requestSubmit()
  }

  hiddenInput(name, value) {
    const input = document.createElement("input")
    input.type = "hidden"
    input.name = name
    input.value = value
    return input
  }

  get csrfToken() {
    return document.querySelector("meta[name='csrf-token']")?.content
  }

  // Explicit, non-blocking failure: never auto-redirect, never silently no-op.
  // Copy differs by reason; both offer the same two choices plus dismiss.
  showLocationError(status) {
    const message =
      status === "denied"
        ? "Spot2fish can't access your location. Enable location access in Settings to mark spots here, or enter the spot manually."
        : "Couldn't get your location — Location Services may be off, or there's no signal. Turn on Location Services in Settings, or enter the spot manually."

    this.locationDialog = this.buildLocationDialog(message)
    document.body.appendChild(this.locationDialog)

    if (typeof this.locationDialog.showModal === "function") {
      this.locationDialog.showModal()
    } else {
      this.locationDialog.setAttribute("open", "") // jsdom / very old browsers
    }
  }

  buildLocationDialog(message) {
    const dialog = document.createElement("dialog")
    dialog.className = "m3-location-dialog"
    dialog.setAttribute("aria-label", "Location unavailable")

    const body = document.createElement("p")
    body.className = "m3-location-dialog__body"
    body.textContent = message

    const actions = document.createElement("div")
    actions.className = "m3-location-dialog__actions"

    // "Enter it manually" → the full New Spot form (MapKit picker + manual
    // lat/long) records a spot without device location. Reliable fallback.
    const manual = this.dialogButton("manual", "Enter it manually", "m3-btn m3-btn--filled", () => {
      dialog.close()
      window.location.assign(this.newSpotUrlValue)
    })

    // "Open Settings" asks the shell to deep-link iOS Settings so the angler
    // can enable location, then come back and tap again.
    const settings = this.dialogButton("settings", "Open Settings", "m3-btn m3-btn--tonal", () => {
      dialog.close()
      this.openSettings()
    })

    const cancel = this.dialogButton("cancel", "Not now", "m3-btn m3-btn--text", () => dialog.close())

    actions.append(manual, settings, cancel)
    dialog.append(body, actions)

    dialog.addEventListener("click", (event) => {
      if (event.target === dialog) dialog.close() // backdrop dismiss
    })
    dialog.addEventListener("close", () => dialog.remove())

    return dialog
  }

  dialogButton(role, label, className, onClick) {
    const button = document.createElement("button")
    button.type = "button"
    button.className = className
    button.dataset.role = role
    button.textContent = label
    button.addEventListener("click", onClick)
    return button
  }

  openSettings() {
    // TODO(iOS native pass): add an `openSettings` action to
    // GeolocationComponent.swift that calls
    // UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!).
    // Until that Swift side ships, this message is a harmless no-op in the shell
    // — the "Enter it manually" choice above is the reliable fallback and works
    // today without any native change.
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
