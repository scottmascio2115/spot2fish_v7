import { describe, it, expect } from "vitest"
import { readdirSync, readFileSync } from "node:fs"
import { join, relative } from "node:path"

// app/javascript/controllers/index.js is generated (`bin/rails
// stimulus:manifest:update`). A controller file it does not register is
// bundled but never connects, and nothing in the page says so. This pins the
// manifest to the files on disk (docs/engineering_principles.md).
const dir = "app/javascript/controllers"

function controllerFiles(folder) {
  return readdirSync(folder, { withFileTypes: true }).flatMap((entry) => {
    const path = join(folder, entry.name)
    if (entry.isDirectory()) return controllerFiles(path)
    return entry.name.endsWith("_controller.js") ? [path] : []
  })
}

// bridge/map_picker_controller.js -> bridge--map-picker
function identifier(path) {
  return relative(dir, path)
    .replace(/_controller\.js$/, "")
    .replaceAll("/", "--")
    .replaceAll("_", "-")
}

describe("Stimulus manifest", () => {
  const manifest = readFileSync(join(dir, "index.js"), "utf8")
  const registered = [...manifest.matchAll(/application\.register\("([^"]+)"/g)].map((match) => match[1])

  it("registers every controller file, and nothing that is gone", () => {
    expect(registered.sort()).toEqual(controllerFiles(dir).map(identifier).sort())
  })
})
