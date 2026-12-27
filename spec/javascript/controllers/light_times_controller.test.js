import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import LightTimesController from "../../../app/javascript/controllers/light_times_controller.js"
import { flush, mount, teardown } from "../test_helper.js"

const DEVICE = "Times are in your device's time zone."
const REFRESH = "Refresh the page for today's times."

// As app/views/spots/_light_times.html.erb renders it: a list of
// [solar noon, first light, ...] instants per day, the second and third shown.
const html = (days) => `
  <div id="light_times" data-controller="light-times" data-action="visibilitychange@document->light-times#show">
    ${days.map(([noon, ...times], index) => `
      <div data-light-times-target="day" data-noon="${noon}"${index === 1 || index === 2 ? "" : " hidden"}>
        <p data-light-times-target="heading">Server date ${index}</p>
        ${times.map((time) => `<p>Sunrise <time datetime="${time}">${time.slice(11, 16)} UTC</time></p>`).join("")}
      </div>`).join("")}
    <p data-light-times-target="zone">Times are in UTC.</p>
  </div>`

// Four days from `first` (a UTC date), each with its noon and sunrise at the
// given UTC clock times.
const daysFrom = (first, noon, sunrise) => [0, 1, 2, 3].map((offset) => {
  const date = new Date(Date.parse(`${first}T00:00:00Z`) + offset * 86_400_000).toISOString().slice(0, 10)
  return [`${date}T${noon}:00Z`, `${date}T${sunrise}:00Z`]
})

describe("light_times_controller", () => {
  const zone = process.env.TZ

  const phone = (timeZone, now) => {
    process.env.TZ = timeZone
    vi.setSystemTime(new Date(now))
  }

  const load = (days) => mount("light-times", LightTimesController, html(days))
  const shown = () => [...document.querySelectorAll("[data-noon]")].filter((day) => !day.hidden)
  const label = (day) => day.querySelector("p").textContent
  // ICU puts a narrow no-break space before AM and PM.
  const clocks = (day) => [...day.querySelectorAll("time")].map((time) => time.textContent.replace(/\s/g, " "))
  const zoneLine = () => document.querySelector("[data-light-times-target='zone']").textContent
  // [heading, solar noon's date, first clock time] of each day on show.
  const card = () => shown().map((day) => [label(day), day.dataset.noon.slice(0, 10), clocks(day)[0]])
  const comeBack = () => document.dispatchEvent(new Event("visibilitychange"))

  beforeEach(() => {
    vi.useFakeTimers()
  })

  afterEach(() => {
    teardown()
    vi.useRealTimers()
    if (zone === undefined) delete process.env.TZ
    else process.env.TZ = zone
  })

  it("formats each time in the device's zone", async () => {
    const days = daysFrom("2026-12-24", "18:17", "14:02")
    phone("America/Chicago", "2026-12-25T18:00:00Z")
    await load(days)
    expect(card()).toEqual([["Today", "2026-12-25", "8:02 AM"], ["Tomorrow", "2026-12-26", "8:02 AM"]])
    expect(zoneLine()).toBe(DEVICE)

    phone("Asia/Tokyo", "2026-12-25T18:00:00Z")
    await load(days)
    // 3 am on the 26th in Tokyo; solar noon of the 25th is 3:17 am there.
    expect(card()).toEqual([["Today", "2026-12-25", "11:02 PM"], ["Tomorrow", "2026-12-26", "11:02 PM"]])
    expect(zoneLine()).toBe(DEVICE)
  })

  it("leaves 12 or 24 hours to the device", async () => {
    const format = vi.spyOn(Date.prototype, "toLocaleTimeString")
    phone("America/Chicago", "2026-12-25T18:00:00Z")
    await load(daysFrom("2026-12-24", "18:17", "14:02"))
    expect(format).toHaveBeenCalledWith([], { hour: "numeric", minute: "2-digit" })
    format.mockRestore()
  })

  it("spring forward: today and tomorrow use their own offset", async () => {
    // Clocks go forward at 2 am on 2027-03-14 in Chicago.
    phone("America/Chicago", "2027-03-13T18:00:00Z")
    await load(daysFrom("2027-03-12", "18:27", "12:35"))
    expect(card()).toEqual([["Today", "2027-03-13", "6:35 AM"], ["Tomorrow", "2027-03-14", "7:35 AM"]])
  })

  it("fall back: tomorrow is the next calendar day", async () => {
    // 2027-11-07 has 25 hours in Chicago: at 12:30 am, 24 hours later is still the 7th.
    phone("America/Chicago", "2027-11-07T05:30:00Z")
    await load(daysFrom("2027-11-06", "18:01", "12:58"))
    expect(card()).toEqual([["Today", "2027-11-07", "6:58 AM"], ["Tomorrow", "2027-11-08", "6:58 AM"]])
  })

  it("9 pm in Chicago is still today", async () => {
    phone("America/Chicago", "2026-12-26T03:00:00Z")
    await load(daysFrom("2026-12-24", "18:17", "14:02"))
    expect(card().map(([heading, date]) => [heading, date])).toEqual([["Today", "2026-12-25"], ["Tomorrow", "2026-12-26"]])
  })

  it("early morning in Tokyo is already the next day", async () => {
    // 6 am on the 26th in Tokyo; the server's UTC date is still the 25th.
    phone("Asia/Tokyo", "2026-12-25T21:00:00Z")
    await load(daysFrom("2026-12-25", "02:41", "21:48"))
    expect(card().map(([heading, date]) => [heading, date])).toEqual([["Today", "2026-12-26"], ["Tomorrow", "2026-12-27"]])
  })

  it("counts a solar noon at the very start of the device's day as that day", async () => {
    phone("UTC", "2026-12-25T18:00:00Z")
    await load(daysFrom("2026-12-24", "00:00", "14:02"))
    expect(card().map(([heading, date]) => [heading, date])).toEqual([["Today", "2026-12-25"], ["Tomorrow", "2026-12-26"]])
  })

  it("picks again when the page becomes visible after midnight", async () => {
    phone("America/Chicago", "2026-12-26T03:00:00Z")
    await load(daysFrom("2026-12-24", "18:17", "14:02"))

    vi.setSystemTime(new Date("2026-12-26T12:00:00Z"))
    comeBack()

    expect(card()).toEqual([["Today", "2026-12-26", "8:02 AM"], ["Tomorrow", "2026-12-27", "8:02 AM"]])
    expect(zoneLine()).toBe(DEVICE)
  })

  it("asks for a refresh when the days have run out", async () => {
    phone("America/Chicago", "2026-12-25T18:00:00Z")
    await load(daysFrom("2026-12-24", "18:17", "14:02"))

    // The last day alone is no today and tomorrow; later there is no day at all.
    for (const now of ["2026-12-27T18:00:00Z", "2026-12-31T18:00:00Z"]) {
      vi.setSystemTime(new Date(now))
      comeBack()
      expect(shown()).toEqual([])
      expect(zoneLine()).toBe(REFRESH)
    }
  })

  it("gives the same result when connected twice (Turbo's cached page)", async () => {
    phone("America/Chicago", "2026-12-25T18:00:00Z")
    await load(daysFrom("2026-12-24", "18:17", "14:02"))
    const first = document.body.innerHTML

    // Turbo puts back a copy of the page as the script left it.
    document.body.innerHTML = ""
    await flush()
    document.body.innerHTML = first
    await flush()

    expect(document.body.innerHTML).toBe(first)
    expect(card()).toEqual([["Today", "2026-12-25", "8:02 AM"], ["Tomorrow", "2026-12-26", "8:02 AM"]])
  })
})
