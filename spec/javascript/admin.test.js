import { describe, it, expect, beforeAll } from "vitest"

// The admin-only bundle (layouts/admin): the chart libraries, kept out of the
// bundle every angler downloads.
describe("admin bundle", () => {
  beforeAll(async () => {
    await import("../../app/javascript/admin.js")
  }, 60_000)

  it("exposes Chartkick with the Chart.js adapter the admin charts need", () => {
    expect(window.Chartkick).toBeDefined()
    expect(window.Chartkick.adapters.map((adapter) => adapter.name)).toContain("chartjs")
  })
})
