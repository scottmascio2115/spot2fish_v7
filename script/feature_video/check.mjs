// bin/feature-video check DIR
import { existsSync, readFileSync } from "node:fs"
import { join } from "node:path"
import { pathToFileURL } from "node:url"
import { problems, visibleText } from "./timeline.mjs"

export function load(dir) {
  const read = (path, empty) => (existsSync(join(dir, path)) ? JSON.parse(readFileSync(join(dir, path), "utf8")) : empty)
  return { video: read("video.json"), spoken: read("voice/spoken.json", []), screens: read("screens.json", {}) }
}

export function check(dir) {
  const { video, spoken, screens } = load(dir)
  const found = problems(video, { spoken, screens })
  found.forEach((problem) => console.error(`problem: ${problem}`))
  return { video, screens, ok: found.length === 0 }
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { video, screens, ok } = check(process.argv[2])
  console.log("Read every line. Could it offend anyone, name a real person or place someone fishes, or look made up?")
  visibleText(video, screens).forEach((text) => console.log(`  ${text}`))
  console.log(ok ? "timeline ok" : "not ready")
  process.exitCode = ok ? 0 : 1
}
