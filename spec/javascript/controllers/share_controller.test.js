import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import ShareController from "../../../app/javascript/controllers/share_controller.js"
import { mount, teardown } from "../test_helper.js"

const URL_VALUE = "https://example.com/c/token--signature"
const TITLE = "24 in walleye on Spot2fish"
const NOTE = "Anyone with the link can see this catch. Private spots stay secret."
const COPIED = `Link copied. ${NOTE}`
const HTML = `
  <div data-controller="share" data-share-url-value="${URL_VALUE}" data-share-title-value="${TITLE}">
    <button type="button" aria-label="Share Walleye" data-action="share#share">Share</button>
    <span role="status" data-share-target="status"></span>
    <input type="text" readonly hidden data-share-target="field">
  </div>
`

const failure = (name) => Object.assign(new Error(name), { name })

describe("share_controller", () => {
  let controller, button, status, field, sheet, writeText

  // jsdom has neither API, so each example says what the browser offers.
  const offer = (name, value) => Object.defineProperty(navigator, name, { value, configurable: true })

  const load = async (html = HTML) => {
    let element
    ;({ controller, element } = await mount("share", ShareController, html))
    button = element.querySelector("button")
    status = element.querySelector("[role='status']")
    field = element.querySelector("input")
  }

  const tap = async () => {
    button.click()
    // Every step of a tap is a promise that settles at once here.
    await new Promise((resolve) => setTimeout(resolve))
  }

  const expectNothingShown = () => {
    expect(status.textContent).toBe("")
    expect(field.hidden).toBe(true)
  }

  const expectNote = () => {
    expect(status.textContent).toBe(NOTE)
    expect(field.hidden).toBe(true)
  }

  beforeEach(async () => {
    sheet = vi.fn().mockResolvedValue(undefined)
    writeText = vi.fn().mockResolvedValue(undefined)
    offer("share", undefined)
    offer("clipboard", { writeText })
    await load()
  })

  afterEach(() => {
    teardown()
    delete navigator.share
    delete navigator.clipboard
  })

  it("opens the share sheet", async () => {
    offer("share", sheet)
    await tap()

    expect(sheet).toHaveBeenCalledTimes(1)
    expect(sheet).toHaveBeenCalledWith({ title: TITLE, url: URL_VALUE })
    expect(writeText).not.toHaveBeenCalled()
    expectNote()
  })

  it("says what the link shows as the sheet opens", async () => {
    const said = []
    sheet.mockImplementation(() => {
      said.push(status.textContent)
      return new Promise(() => {}) // still open
    })
    offer("share", sheet)
    // In the same tick as the tap: a browser opens the sheet only then.
    button.click()
    expect(said).toEqual([NOTE])
    expectNote()

    // Every tap opens it, with nothing remembered from the one before.
    button.click()
    expect(said).toEqual([NOTE, NOTE])
  })

  it("ignores a dismissed sheet", async () => {
    offer("share", sheet.mockRejectedValue(failure("AbortError")))
    await tap()

    expect(sheet).toHaveBeenCalledTimes(1)
    expect(writeText).not.toHaveBeenCalled()
    expectNote()
  })

  it("copies when the sheet refuses to open", async () => {
    offer("share", sheet.mockRejectedValue(failure("NotAllowedError")))
    let whileCopying
    writeText.mockImplementation(async () => { whileCopying = status.textContent })
    await tap()

    expect(whileCopying).toBe("")
    expect(writeText).toHaveBeenCalledWith(URL_VALUE)
    expect(status.textContent).toBe(COPIED)
  })

  it("copies and confirms", async () => {
    await tap()

    expect(writeText).toHaveBeenCalledWith(URL_VALUE)
    expect(status.textContent).toBe(COPIED)
    expect(field.hidden).toBe(true)
  })

  it("announces a second copy too", async () => {
    await tap()
    let finish
    writeText.mockReturnValue(new Promise((resolve) => { finish = resolve }))
    await tap()
    expect(status.textContent).toBe("")

    finish()
    await tap()
    expect(status.textContent).toBe(COPIED)
  })

  it("shows the link when copying fails", async () => {
    writeText.mockRejectedValue(failure("NotAllowedError"))
    await tap()

    expect(status.textContent).toBe(NOTE)
    expect(field.hidden).toBe(false)
    expect(field.value).toBe(URL_VALUE)
    expect(document.activeElement).toBe(field)
    expect(field.value.slice(field.selectionStart, field.selectionEnd)).toBe(URL_VALUE)
  })

  it("shows the link where there is no clipboard at all", async () => {
    offer("clipboard", undefined)
    await tap()

    expect(field.hidden).toBe(false)
    expect(field.value).toBe(URL_VALUE)
  })

  it("hides the link again when a later try copies it", async () => {
    writeText.mockRejectedValueOnce(failure("NotAllowedError"))
    await tap()
    await tap()

    expect(status.textContent).toBe(COPIED)
    expect(field.hidden).toBe(true)
  })

  it("starts clean on a page Turbo restores from its cache", async () => {
    await load(HTML.replace("></span>", ">Link copied</span>").replace(" hidden", ""))

    expect(controller).toBeTruthy()
    expectNothingShown()
  })
})
