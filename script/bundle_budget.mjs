// Bundle size budgets: `yarn budget` (and e2e/gates/bundle_budget.spec.ts, so
// the Playwright job fails when one is exceeded).
//
// Weighs what a deploy ships: the JavaScript bundles built exactly as
// `NODE_ENV=production yarn build` builds them (esbuild.config.mjs, minified)
// and the stylesheets as `yarn build:css` builds them, each gzipped at level 9,
// which is what the asset pipeline writes next to every file and what a
// browser downloads. Nothing is written to disk.
//
// A budget is the size on the day it was set plus a few percent of headroom.
// Going over is a decision, not an accident: find what grew (the table printed
// on failure lists each bundle's heaviest packages), remove it or move it to a
// bundle fewer people load, and only then raise the number here, in the same
// change, with the reason in the commit.
import * as esbuild from "esbuild"
import * as sass from "sass"
import { gzipSync } from "node:zlib"
import { basename } from "node:path"
import { pathToFileURL } from "node:url"
import { buildOptions } from "../esbuild.config.mjs"

// Gzipped bytes. Sizes when set (2026-12): application.js 160.4 kB,
// admin.js 96.5 kB, abraham.js 18.5 kB, application.css 19.8 kB.
export const BUDGETS = {
  // every page: Turbo, Stimulus, Material, Leaflet, flatpickr. +800 for S2F-202,
  // which adds 1,455 B (waiting catches in the logbook, reasons, sign-out) after
  // its markup moved to the page's HTML and its reasons became one module, on
  // top of the 238 B of S2F-220 (light and moon card), merged first. +900 for
  // S2F-203, which adds 907 B (the catch form keeps a simple catch) after it read
  // the form with one FormData, shared the queue's helpers and left its markup,
  // events and texts for the angler that never change to the page's HTML. +100
  // for S2F-175, which adds 86 B (the Share button says what a link shows);
  // moving that sentence to the page's HTML saved about 55 B, still over the old
  // limit, and would repeat it on every shared card.
  // +300 for the /blog list (keyboard focus, Back and the screen reader's result
  // survive a filter), which adds about 200 B after its listeners moved to the
  // page's HTML. +100 for S2F-233, which adds 55 B (a quick Back keeps the
  // reader's place) on top of S2F-230 (catch times in the angler's zone), merged
  // first, which alone leaves 3 B under the old limit. +100 for S2F-231, which
  // adds 55 B (bite mode and waiting catches keep the angler's zone): 7 B over
  // the old limit after trimming.
  "application.js": 167_300,
  "admin.js": 100_000,       // admin layout only: Chart.js, Chartkick, date adapter
  "abraham.js": 19_500,      // onboarding tour runtime: Shepherd
  "frame_missing.js": 300,
  // Built on its own only because it sits beside application.js, which bundles it.
  "restore_scroll.js": 300,
  "application.css": 21_000,
  "agentic_flow.css": 6_000, // /agentic-flow only, so the app's stylesheet doesn't carry it
  // /blog only, likewise. +300 for tags, title search and learning paths,
  // +300 for the author, path icons and the phone layout of posts, +500 for the
  // 2014 career change pages, a section that looks different from the posts,
  // +400 for the story in front of them: a timeline of chapters and a diff.
  "blog.css": 2_200,
  "career_2014.css": 1_200, // Scott's pages from 2014 only: their look from back then
  "catch_share.css": 600,   // /c/<token> only, likewise
}

const gzipped = (bytes) => gzipSync(bytes, { level: 9 }).length
const kb = (bytes) => `${(bytes / 1000).toFixed(1)} kB`

// The packages that weigh most in one bundle, from esbuild's metafile.
function heaviest(output) {
  const byPackage = {}
  for (const [input, { bytesInOutput }] of Object.entries(output?.inputs ?? {})) {
    const name = input.match(/node_modules\/((?:@[^/]+\/)?[^/]+)/)?.[1] ?? "(app code)"
    byPackage[name] = (byPackage[name] ?? 0) + bytesInOutput
  }
  return Object.entries(byPackage).sort((a, b) => b[1] - a[1]).slice(0, 5)
    .map(([name, bytes]) => `${name} ${kb(bytes)}`).join(", ")
}

export async function measure() {
  const result = await esbuild.build({ ...buildOptions(true), write: false, metafile: true, logLevel: "silent" })
  const sizes = result.outputFiles.map((file) => {
    const name = basename(file.path)
    const output = Object.entries(result.metafile.outputs).find(([path]) => basename(path) === name)?.[1]
    return { name, raw: file.contents.length, gzip: gzipped(file.contents), detail: heaviest(output) }
  })
  for (const name of ["application", "agentic_flow", "blog", "career_2014", "catch_share"]) {
    const css = sass.compile(`app/assets/stylesheets/${name}.scss`, { style: "compressed", loadPaths: ["node_modules"] }).css
    sizes.push({ name: `${name}.css`, raw: Buffer.byteLength(css), gzip: gzipped(Buffer.from(css)), detail: "" })
  }
  return sizes
}

export async function check() {
  const sizes = await measure()
  const lines = []
  const failures = []
  for (const { name, raw, gzip, detail } of sizes) {
    const budget = BUDGETS[name]
    if (budget === undefined) {
      failures.push(`${name} has no budget: add one to BUDGETS in script/bundle_budget.mjs (it is ${kb(gzip)} gzipped).`)
      continue
    }
    const over = gzip > budget
    lines.push(`${over ? "OVER" : "ok  "}  ${name.padEnd(18)} ${kb(gzip).padStart(9)} gzipped of ${kb(budget).padStart(9)}  (${kb(raw)} minified)`)
    if (over) {
      failures.push(`${name} is ${kb(gzip)} gzipped, ${kb(gzip - budget)} over its ${kb(budget)} budget.`
        + (detail ? ` Heaviest: ${detail}.` : ""))
    }
  }
  for (const name of Object.keys(BUDGETS)) {
    if (!sizes.some((size) => size.name === name)) failures.push(`${name} has a budget but was not built: remove it from BUDGETS.`)
  }
  return { lines, failures }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { lines, failures } = await check()
  console.log(lines.join("\n"))
  if (failures.length) {
    console.error(`\nBundle budget exceeded:\n  ${failures.join("\n  ")}\n\nSee the header of script/bundle_budget.mjs for what to do.`)
    process.exit(1)
  }
}
