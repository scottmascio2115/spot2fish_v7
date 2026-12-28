import { Controller } from "@hotwired/stimulus"

// A moment as a datetime-local field writes it: in the phone's own time when
// the form has a zone, else in UTC.
export const fieldTime = (date, zone) =>
  new Date(date - (zone ? date.getTimezoneOffset() * 60_000 : 0)).toISOString().slice(0, 16)

// The catch form's blank hidden zone field (S2F-230): fills in the phone's time
// zone and turns the time the server opened "When?" with (UTC) into the
// phone's. Only the attribute, so a time already typed stays; Turbo's copy of
// the page after Back then has both, and is left alone.
export default class extends Controller {
  connect() {
    const { timeZone } = Intl.DateTimeFormat().resolvedOptions()
    if (this.element.value || !timeZone) return

    const when = this.element.form.querySelector("[type=datetime-local]")
    when.setAttribute("value", fieldTime(new Date(`${when.getAttribute("value")}Z`), timeZone))
    this.element.value = timeZone
  }
}
