import { Controller } from "@hotwired/stimulus"

// A moment as a datetime-local field writes it: in the phone's own time when
// the form has a zone, else in UTC.
export const fieldTime = (date, zone) =>
  new Date(date - (zone ? date.getTimezoneOffset() * 60_000 : 0)).toISOString().slice(0, 16)

// Fills in the phone's time zone in a form's blank hidden zone field: the catch
// form's, which is the element itself (S2F-230), or those of every bite mode
// form inside the element (S2F-231).
//
// The catch form also has a "When?", which the server opened in UTC: that
// becomes the phone's time, in the attribute: Turbo's copy of the page after Back then has both,
// and is left alone. A time already in the field stays, whether the angler typed
// it or the browser put it back (Back after a full page load); Material's text
// field lets a changed attribute overwrite the second.
export default class extends Controller {
  connect() {
    const { timeZone } = Intl.DateTimeFormat().resolvedOptions()
    if (!timeZone) return

    for (const field of (this.element.form ?? this.element).querySelectorAll("[name*=zone]")) {
      if (field.value) continue

      const when = field.form.querySelector("[type=datetime-local]")
      const value = when?.value
      const opened = when?.getAttribute("value")
      when?.setAttribute("value", fieldTime(new Date(`${opened}Z`), timeZone))
      if (value !== opened) when.value = value
      field.value = timeZone
    }
  }
}
