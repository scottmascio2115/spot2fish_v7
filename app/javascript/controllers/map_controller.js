import { Controller } from "@hotwired/stimulus"
import L from "leaflet"

// Renders a small, non-interactive Leaflet map pinning a single spot, using
// free OpenStreetMap tiles (no API key). The coordinates passed in are already
// privacy-adjusted server-side (rounded for non-owners), so this controller
// just plots whatever lat/lng it's given. A circleMarker is used instead of the
// default image marker so esbuild doesn't need Leaflet's icon image assets.
export default class extends Controller {
  static values = {
    lat: Number,
    lng: Number,
    zoom: { type: Number, default: 12 }
  }

  connect() {
    // Stimulus defaults a missing Number value to 0, and reads a blank one
    // (data-map-lng-value="") as 0 too, because Number("") is 0. Either would
    // pin the spot on the equator or the prime meridian, so both attributes
    // must hold something before the numbers are trusted.
    if (!this.hasCoordinate("lat") || !this.hasCoordinate("lng")) return
    if (!Number.isFinite(this.latValue) || !Number.isFinite(this.lngValue)) return

    // A feed page holds a map per spot card, most of them far below the fold;
    // drawing each on connect fetched a dozen tiles apiece for maps nobody had
    // scrolled to. Draw a map when its card comes near the viewport instead.
    if (typeof IntersectionObserver === "undefined") return this.draw()

    this.observer = new IntersectionObserver((entries) => {
      if (!entries.some((entry) => entry.isIntersecting)) return
      this.stopObserving()
      this.draw()
    }, { rootMargin: "200px" })
    this.observer.observe(this.element)
  }

  draw() {
    if (this.map) return

    this.map = L.map(this.element, {
      center: [this.latValue, this.lngValue],
      zoom: this.zoomValue,
      zoomControl: false,
      scrollWheelZoom: false,
      dragging: false,
      doubleClickZoom: false,
      boxZoom: false,
      keyboard: false,
      attributionControl: true
    })

    L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: 19,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
    }).addTo(this.map)

    L.circleMarker([this.latValue, this.lngValue], {
      radius: 8,
      color: "#ffffff",
      weight: 2,
      fillColor: "#1565c0",
      fillOpacity: 1
    }).addTo(this.map)

    // The card may be hidden/animating when the map mounts; recalculate size
    // once it's laid out so tiles don't render grey.
    requestAnimationFrame(() => this.map.invalidateSize())
  }

  hasCoordinate(name) {
    const raw = this.element.getAttribute(`data-map-${name}-value`)
    return raw !== null && raw.trim() !== ""
  }

  stopObserving() {
    this.observer?.disconnect()
    this.observer = null
  }

  disconnect() {
    this.stopObserving()
    if (this.map) {
      this.map.remove()
      this.map = null
    }
  }
}
