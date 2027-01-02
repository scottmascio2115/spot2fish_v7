// Real app screens for a feature video, taken at phone size from a local
// server (never production). Write a short script per feature, outside the repo:
//
//   import { phone } from "/path/to/repo/script/feature_video/capture.mjs"
//   const p = await phone("/tmp/feature-videos/bite_mode")
//   await p.visit("/spots/12")
//   await p.shot("spot")                                  // spot.png and its text
//   await p.tap("open", p.page.getByRole("link", { name: "Bite mode" }))
//   await p.page.waitForSelector(".m3-bite-mode")
//   await p.shot("start")
//   await p.mark("tally", p.page.locator("#bite_tally"))  // a box to highlight
//   await p.close()                                       // screens.json, points.json
import { mkdirSync, writeFileSync } from "node:fs"
import { join } from "node:path"
import { launch } from "./browser.mjs"
import { SCREEN } from "./timeline.mjs"

const SETTLE_MS = 700

export async function phone(dir, { url = "http://localhost:3000", email = "sam.carter@spot2fish.test", password = "password", timeZone = "America/New_York" } = {}) {
  if (!["localhost", "127.0.0.1"].includes(new URL(url).hostname)) throw new Error("only a local server: real anglers' data is never filmed")

  mkdirSync(dir, { recursive: true })
  const browser = await launch()
  const context = await browser.newContext({
    viewport: SCREEN, deviceScaleFactor: 3, isMobile: true, hasTouch: true, timezoneId: timeZone,
  })
  const page = await context.newPage()
  const screens = {}
  const points = {}

  // Map tiles never load in the cloud, so waiting for a quiet network can time out.
  const visit = async (path) => {
    await page.goto(new URL(path, url).href)
    await page.waitForLoadState("networkidle", { timeout: 5000 }).catch(() => {})
    await page.evaluate(() => document.fonts.ready)
  }
  const shot = async (name) => {
    await page.waitForTimeout(SETTLE_MS)
    await page.screenshot({ path: join(dir, `${name}.png`) })
    // Only what is inside the picture, form values included.
    screens[name] = await page.evaluate(() => {
      const seen = (box) => box.width > 0 && box.height > 0 && box.bottom > 0 && box.top < innerHeight && box.right > 0 && box.left < innerWidth
      const lines = []
      const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT)
      while (walk.nextNode()) {
        const parent = walk.currentNode.parentElement
        if (parent.closest("[class*=material-symbols], script, style") || !parent.checkVisibility()) continue
        const range = document.createRange()
        range.selectNodeContents(walk.currentNode)
        if (seen(range.getBoundingClientRect())) lines.push(walk.currentNode.data)
      }
      for (const field of document.querySelectorAll("input:not([type=hidden]):not([type=password]), textarea, select")) {
        if (field.checkVisibility() && seen(field.getBoundingClientRect())) lines.push(field.selectedOptions?.[0]?.text ?? field.value, field.placeholder ?? "")
      }
      for (const image of document.querySelectorAll("img[alt]")) if (seen(image.getBoundingClientRect())) lines.push(image.alt)
      return [...new Set(lines.map((line) => line.replace(/\s+/g, " ").trim()).filter(Boolean))]
    })
  }
  // Remembers where the finger goes (for `taps` in video.json), then taps.
  const tap = async (name, locator) => {
    await locator.scrollIntoViewIfNeeded()
    const box = await locator.boundingBox()
    points[name] = { x: Math.round(box.x + box.width / 2), y: Math.round(box.y + box.height / 2) }
    await locator.click()
  }
  // Remembers where something is on the screen (for `highlights`).
  const mark = async (name, locator) => {
    const { x, y, width, height } = await locator.boundingBox()
    points[name] = { x: Math.round(x), y: Math.round(y), width: Math.round(width), height: Math.round(height) }
  }
  const close = async () => {
    writeFileSync(join(dir, "screens.json"), JSON.stringify(screens, null, 1))
    writeFileSync(join(dir, "points.json"), JSON.stringify(points, null, 1))
    await browser.close()
  }

  await visit("/users/sign_in")
  await page.fill("input[type=email]", email)
  await page.fill("input[type=password]", password)
  await page.press("input[type=password]", "Enter")
  await page.waitForURL((to) => !to.pathname.includes("sign_in"))
  return { page, visit, shot, tap, mark, close }
}
