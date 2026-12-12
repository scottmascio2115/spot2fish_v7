// Admin-only bundle: the dashboard and analytics charts. Chart.js, Chartkick
// and the date adapter are about a third of the minified JavaScript, and only
// admins ever see a chart, so they are kept out of application.js and loaded
// by layouts/admin alone (script/bundle budgets: e2e/gates/bundle_budget.spec.ts).
//
// Chartkick reads the JSON payloads emitted by the chartkick gem's view helpers
// and (re)renders them on turbo:load, so admin charts survive Turbo navigations
// without extra wiring. Each chart's inline script waits for the
// `chartkick:load` event when it runs before this bundle has loaded.
import Chartkick from "chartkick"
import { Chart } from "chart.js/auto"
import "chartjs-adapter-date-fns"
Chartkick.use(Chart)
window.Chartkick = Chartkick
