// Writes a coordinate into a readonly Material (<md-outlined-text-field>) lat/long
// field and flashes it, matching the web Google-map path (setCoordinateField in
// application.js). Shared by bridge--map-picker and bridge--geolocation so both the
// native map picker and "use my location" update the spot form the same way.
// Dispatches both `input` and `change` (bubbling) so any listeners react.
export function setCoordinate(field, value) {
  if (!field) return
  field.value = value
  // Restart the pulse so repeated picks flash every time.
  field.classList.remove("m3-pulse")
  void field.offsetWidth
  field.classList.add("m3-pulse")
  field.dispatchEvent(new Event("input", { bubbles: true }))
  field.dispatchEvent(new Event("change", { bubbles: true }))
}
