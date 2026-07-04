import { BridgeComponent } from "@hotwired/hotwire-native-bridge"
import { setCoordinate } from "./coordinate_fields"

// Spot-form location picker for the iOS shell: opens a native MapKit screen
// (draggable pin + search) and writes the chosen coordinates back into the
// form's readonly lat/long fields. Replaces the Google map + Places search
// the web form uses. Only loads inside the app (BridgeComponent.shouldLoad).
export default class extends BridgeComponent {
  static component = "map-picker"
  static targets = ["lat", "long"]

  pick(event) {
    event.preventDefault()
    this.send("pick", this.currentCoordinates(), (message) => {
      const { latitude, longitude } = message.data
      if (latitude == null || longitude == null) return
      setCoordinate(this.latTarget, latitude)
      setCoordinate(this.longTarget, longitude)
    })
  }

  currentCoordinates() {
    return {
      latitude: parseFloat(this.latTarget.value) || null,
      longitude: parseFloat(this.longTarget.value) || null
    }
  }
}
