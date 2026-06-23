import { Controller } from "@hotwired/stimulus"

// Asks the browser for the angler's location and reloads Discover scoped to
// public spots near them (?lat=&lng=). Disables the button while the browser
// prompt is open and quietly restores it if permission is denied or unavailable.
export default class extends Controller {
  static values = { url: String }
  static targets = ["button"]

  locate(event) {
    event.preventDefault()
    if (!navigator.geolocation) return

    this.setBusy(true)
    navigator.geolocation.getCurrentPosition(
      (position) => this.redirect(position),
      () => this.setBusy(false)
    )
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
}
