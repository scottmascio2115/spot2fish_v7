// bin/feature-video build DIR, and `still DIR 1,5,9` (seconds as the second argument).
import { execFileSync } from "node:child_process"
import { copyFileSync, mkdirSync, rmSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { launch } from "./browser.mjs"
import { check, load } from "./check.mjs"

const FPS = 30
const TABS = 4
const here = dirname(fileURLToPath(import.meta.url))
const [dir, seconds] = process.argv.slice(2)

async function render(video, moments, pathOf) {
  copyFileSync(join(here, "stage.html"), join(dir, "stage.html"))
  copyFileSync(join(here, "logo.png"), join(dir, "logo.png"))
  const browser = await launch()
  await Promise.all([...Array(TABS).keys()].map(async (tab) => {
    const page = await browser.newPage({ viewport: { width: 1080, height: 1350 } })
    await page.goto(pathToFileURL(join(dir, "stage.html")).href)
    await page.evaluate((data) => window.setUp(data), video)
    for (let i = tab; i < moments.length; i += TABS) {
      await page.evaluate((at) => window.show(at), moments[i])
      const path = pathOf(i)
      await page.screenshot(path.endsWith(".jpg") ? { path, type: "jpeg", quality: 95 } : { path })
    }
  }))
  await browser.close()
}

function mix(video, frames) {
  const wavs = video.lines.flatMap((_, i) => ["-i", join(dir, "voice", `${i}.wav`)])
  const delays = video.lines.map((line, i) => `[${i + 1}:a]aresample=48000,adelay=${Math.round(line.at * 1000)}[a${i}]`)
  const voices = video.lines.map((_, i) => `[a${i}]`).join("")
  const sound = `${delays.join(";")};${voices}amix=inputs=${video.lines.length}:normalize=0,loudnorm=I=-16:TP=-1.5,aresample=48000,apad[a]`
  const out = join(dir, "video.mp4")
  execFileSync("ffmpeg", ["-v", "error", "-y", "-framerate", `${FPS}`, "-i", join(frames, "%04d.jpg"), ...wavs,
    "-filter_complex", sound, "-map", "0:v", "-map", "[a]", "-t", `${video.length}`,
    "-c:v", "libx264", "-preset", "fast", "-crf", "17", "-pix_fmt", "yuv420p", "-color_range", "tv", "-vf", "scale=out_range=tv",
    "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", out], { stdio: "inherit" })
  return out
}

if (seconds) {
  const moments = seconds.split(",").map(Number)
  await render(load(dir).video, moments, (i) => join(dir, `still-${moments[i]}.png`))
} else {
  const { video, ok } = check(dir)
  if (!ok) process.exit(1)
  const frames = join(dir, "frames")
  rmSync(frames, { recursive: true, force: true })
  mkdirSync(frames)
  const moments = [...Array(Math.round(video.length * FPS)).keys()].map((i) => i / FPS)
  await render(video, moments, (i) => join(frames, `${String(i).padStart(4, "0")}.jpg`))
  console.log(mix(video, frames))
  rmSync(frames, { recursive: true })
}
