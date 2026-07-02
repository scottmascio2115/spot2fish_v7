import { Controller } from "@hotwired/stimulus"

// Google Places Autocomplete on a location input — the same type-ahead used by
// the New Spot map's search box. Picking a suggestion navigates to urlValue
// with the place's exact lat/lng (plus q for display). Everything degrades to
// the surrounding form's plain GET submit (server-side geocoding) when the
// Maps API is blocked, still loading, or the user types without selecting.
export default class extends Controller {
  static targets = ["input"]
  static values = { url: String }

  connect() {
    this.tryAttach()
  }

  disconnect() {
    clearTimeout(this.retryTimer)
    this.autocomplete = null
  }

  // The Maps script loads async via the layout's &callback=initMap, so it may
  // not exist yet when Turbo renders this page — poll briefly, then give up
  // (the form's fallback path needs no JS).
  tryAttach(attempt = 0) {
    if (window.google?.maps?.places) {
      this.attach()
      return
    }
    if (attempt >= 20) return
    this.retryTimer = setTimeout(() => this.tryAttach(attempt + 1), 250)
  }

  attach() {
    this.autocomplete = new google.maps.places.Autocomplete(this.inputTarget)
    this.autocomplete.addListener("place_changed", () => this.placeChanged())
  }

  placeChanged() {
    const place = this.autocomplete.getPlace()
    const location = place?.geometry?.location
    // Enter without picking a suggestion: let the form submit and the server
    // geocode the raw text instead.
    if (!location) return

    const url = new URL(this.urlValue, window.location.origin)
    url.searchParams.set("lat", location.lat())
    url.searchParams.set("lng", location.lng())
    if (place.name) url.searchParams.set("q", place.name)
    window.location.assign(url.toString())
  }

  // Enter while the suggestion dropdown is open should choose the highlighted
  // place, not race it by submitting the form with half-typed text.
  preventSubmit(event) {
    if (event.key !== "Enter") return

    const dropdown = document.querySelector(".pac-container")
    if (dropdown && dropdown.offsetParent !== null) event.preventDefault()
  }
}
