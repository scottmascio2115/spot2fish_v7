// JS bundle build, run by `yarn build` (and so by jsbundling-rails'
// `javascript:build`, which `assets:precompile` runs on every deploy).
//
//   yarn build           one build
//   yarn build --watch   rebuild on change (Procfile.dev)
//
// Production builds (NODE_ENV=production or RAILS_ENV=production) are minified
// and emit NO source maps: everything in app/assets/builds is published under
// /assets by Sprockets, so a map written there hands the original source to
// anyone who asks for it. Development and test builds stay unminified with
// linked source maps, so they are readable and the watcher stays fast.
import * as esbuild from "esbuild"
import { readdirSync } from "node:fs"
import { join } from "node:path"
import { pathToFileURL } from "node:url"

const sourceDir = "app/javascript"
const production = [process.env.NODE_ENV, process.env.RAILS_ENV].includes("production")

// Every top-level file is its own bundle (application, abraham, admin,
// frame_missing), the same set the old `esbuild app/javascript/*.*` glob
// picked up.
export const entryPoints = () => readdirSync(sourceDir, { withFileTypes: true })
  .filter((entry) => entry.isFile() && entry.name.includes("."))
  .map((entry) => join(sourceDir, entry.name))

// script/bundle_budget.mjs builds with `buildOptions(true)` to weigh exactly
// what a deploy ships.
export const buildOptions = (minified = production) => ({
  entryPoints: entryPoints(),
  bundle: true,
  outdir: "app/assets/builds",
  publicPath: "assets",
  minify: minified,
  sourcemap: !minified,
  logLevel: "info",
})

// Run as a script (`node esbuild.config.mjs`), not when imported.
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (process.argv.includes("--watch")) {
    const context = await esbuild.context(buildOptions())
    await context.watch()
  } else {
    await esbuild.build(buildOptions())
  }
}
