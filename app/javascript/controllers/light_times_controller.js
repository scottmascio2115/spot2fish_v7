import { Controller } from "@hotwired/stimulus"

// "Light and moon" on a spot page (S2F-220). The server renders four days as
// UTC instants; this shows the phone's own today and tomorrow in its own time
// zone. It works from data-noon and datetime, never from the text on the page,
// so it can run again on Turbo's cached copy or when the angler comes back.
export default class extends Controller {
  static targets = ["day", "heading", "zone"]

  connect() {
    this.show()
  }

  show() {
    // Today is the first day whose solar noon is not before the phone's date.
    const midnight = new Date().setHours(0, 0, 0, 0)
    const [today, tomorrow] = this.dayTargets.filter((day) => new Date(day.dataset.noon) >= midnight)

    this.dayTargets.forEach((day, index) => {
      day.hidden = !tomorrow || (day !== today && day !== tomorrow)
      this.headingTargets[index].textContent = day === today ? "Today" : "Tomorrow"
      day.querySelectorAll("time").forEach((time) => {
        time.textContent = new Date(time.dateTime).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })
      })
    })
    this.zoneTarget.textContent = tomorrow
      ? "Times are in your device's time zone."
      : "Refresh the page for today's times."
  }
}
