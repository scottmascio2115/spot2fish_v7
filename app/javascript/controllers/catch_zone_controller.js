import { Controller } from "@hotwired/stimulus"

// A moment as a datetime-local field writes it: in the phone's own time when
// the form has a zone, else in UTC.
export const fieldTime = (date, zone) =>
  new Date(date - (zone ? date.getTimezoneOffset() * 60_000 : 0)).toISOString().slice(0, 16)

// The catch form's blank hidden zone field (S2F-230): fills in the phone's time
// zone and turns the time the server opened "When?" with (UTC) into the
// phone's, in the attribute: Turbo's copy of the page after Back then has both,
// and is left alone. A time already in the field stays, whether the angler typed
// it or the browser put it back (Back after a full page load); Material's text
// field lets a changed attribute overwrite the second.
export default class extends Controller {
  connect() {
    const { timeZone } = Intl.DateTimeFormat().resolvedOptions()
    if (!timeZone || this.element.value) return

    const when = this.element.form.querySelector("[type=datetime-local]")
    const { value } = when
    const opened = when.getAttribute("value")
    when.setAttribute("value", fieldTime(new Date(`${opened}Z`), timeZone))
    if (value !== opened) when.value = value
    this.element.value = timeZone
  }
}
