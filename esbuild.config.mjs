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

const sourceDir = "app/javascript"
const production = [process.env.NODE_ENV, process.env.RAILS_ENV].includes("production")
const watch = process.argv.includes("--watch")

// Every top-level file is its own bundle (application, abraham, frame_missing),
// the same set the old `esbuild app/javascript/*.*` glob picked up.
const entryPoints = readdirSync(sourceDir, { withFileTypes: true })
  .filter((entry) => entry.isFile() && entry.name.includes("."))
  .map((entry) => join(sourceDir, entry.name))

const options = {
  entryPoints,
  bundle: true,
  outdir: "app/assets/builds",
  publicPath: "assets",
  minify: production,
  sourcemap: !production,
  logLevel: "info",
}

if (watch) {
  const context = await esbuild.context(options)
  await context.watch()
} else {
  await esbuild.build(options)
}
