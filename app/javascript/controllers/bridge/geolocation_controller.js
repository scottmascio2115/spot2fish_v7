import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Native replacement for geolocation_controller: asks the iOS shell for the
// device location (CoreLocation) instead of the WKWebView geolocation prompt.
// Only loads inside the app (BridgeComponent.shouldLoad checks the UA), where
// it shares the button with the web controller — the web controller stands
// down when it sees this component advertised.
export default class extends BridgeComponent {
  static component = "geolocation"
  static values = { url: String }
  static targets = ["button"]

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
