import { Controller } from "@hotwired/stimulus"
import L from "leaflet"
import "leaflet.markercluster"

// Interactive full-US map of every publicly listed spot, fetched as JSON from
// the map_data endpoint. Markers cluster at low zoom (leaflet.markercluster);
// clicking one flies the map in and opens a popup linking to the spot's public
// page. Verified house spots arrive with exact coordinates; user public spots
// arrive fuzzed server-side, so maxZoom stays capped — zooming further would
// make an approximate pin look GPS-precise.
//
// Teaser mode (landing page embeds): init is deferred until the element nears
// the viewport, and scroll-wheel zoom / mobile touch-drag are disabled so the
// map never traps page scrolling.
export default class extends Controller {
  static values = {
    url: String,
    showCoords: { type: Boolean, default: false },
    teaser: { type: Boolean, default: false }
  }

  // Continental-US framing; fuzz cap keeps pins honest at ~0.7 mi precision.
  static US_CENTER = [39.8, -98.6]
  static US_ZOOM = 4
  static MAX_ZOOM = 13
  static FLY_TO_ZOOM = 11

  connect() {
    if (this.teaserValue && "IntersectionObserver" in window) {
      this.observer = new IntersectionObserver(
        (entries) => {
          if (!entries.some((entry) => entry.isIntersecting)) return
          this.observer.disconnect()
          this.observer = null
          this.initMap()
        },
        { rootMargin: "200px" }
      )
      this.observer.observe(this.element)
    } else {
      this.initMap()
    }
  }

  initMap() {
    this.map = L.map(this.element, {
      center: this.constructor.US_CENTER,
      zoom: this.constructor.US_ZOOM,
      maxZoom: this.constructor.MAX_ZOOM,
      attributionControl: true,
      ...(this.teaserValue && { scrollWheelZoom: false, dragging: !L.Browser.mobile })
    })

    L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: this.constructor.MAX_ZOOM,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
    }).addTo(this.map)

    requestAnimationFrame(() => this.map.invalidateSize())

    this.loadSpots()
  }

  disconnect() {
    if (this.observer) {
      this.observer.disconnect()
      this.observer = null
    }
    if (this.map) {
      this.map.remove()
      this.map = null
    }
  }

  async loadSpots() {
    if (!this.hasUrlValue) return

    let spots
    try {
      const response = await fetch(this.urlValue, { headers: { Accept: "application/json" } })
      if (!response.ok) return
      spots = await response.json()
    } catch {
      return // tiles still render; markers just don't appear
    }
    if (!this.map) return // navigated away mid-fetch

    const cluster = L.markerClusterGroup({ showCoverageOnHover: false })
    spots.forEach((spot) => {
      if (!Number.isFinite(spot.lat) || !Number.isFinite(spot.lng)) return

      const marker = L.circleMarker([spot.lat, spot.lng], {
        radius: 8,
        color: "#ffffff",
        weight: 2,
        fillColor: "#1565c0",
        fillOpacity: 1
      })
      marker.bindPopup(this.popupHtml(spot))
      marker.on("click", () => {
        this.map.flyTo([spot.lat, spot.lng], this.constructor.FLY_TO_ZOOM)
      })
      cluster.addLayer(marker)
    })
    cluster.addTo(this.map)
  }

  popupHtml(spot) {
    const container = document.createElement("div")
    container.className = "m3-us-map__popup"

    const name = document.createElement("strong")
    name.textContent = spot.name
    container.appendChild(name)

    const place = [spot.city, spot.state].filter(Boolean).join(", ")
    if (place) {
      const location = document.createElement("div")
      location.textContent = place
      container.appendChild(location)
    }

    if (this.showCoordsValue) {
      const coords = document.createElement("div")
      coords.className = "m3-us-map__popup-coords"
      coords.textContent = spot.verified ? `${spot.lat}, ${spot.lng}` : `approx. ${spot.lat}, ${spot.lng}`
      container.appendChild(coords)
    }

    const link = document.createElement("a")
    link.className = "m3-btn m3-btn--text"
    link.href = `/fishing-spots/${spot.slug}`
    link.textContent = "View spot"
    container.appendChild(link)

    return container
  }
}
