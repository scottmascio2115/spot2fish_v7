import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import LightboxController from "../../../app/javascript/controllers/lightbox_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `
  <div data-controller="lightbox">
    <img id="photo" src="/photo-small.jpg" alt="A nice fish"
         data-action="click->lightbox#open" />
    <img id="photo-hires" src="/small.jpg" data-lightbox-src="/full.jpg"
         data-action="click->lightbox#open" />
  </div>
`

describe("lightbox_controller", () => {
  let photo, hires

  beforeEach(async () => {
    await mount("lightbox", LightboxController, HTML)
    photo = document.getElementById("photo")
    hires = document.getElementById("photo-hires")
    // jsdom implements <dialog> but showModal support varies; stub to a no-op
    // that flags the open state so the controller's path is exercised either way.
    HTMLDialogElement.prototype.showModal = vi.fn(function () {
      this.setAttribute("open", "")
    })
    HTMLDialogElement.prototype.close = vi.fn(function () {
      this.removeAttribute("open")
      this.dispatchEvent(new Event("close"))
    })
  })

  afterEach(teardown)

  const dialog = () => document.querySelector("dialog.m3-lightbox")

  it("opens a dialog showing the clicked image", () => {
    photo.dispatchEvent(new Event("click", { bubbles: true }))

    const d = dialog()
    expect(d).not.toBeNull()
    expect(d.querySelector("img.m3-lightbox__img").src).toContain("/photo-small.jpg")
    expect(d.getAttribute("aria-label")).toBe("A nice fish")
  })

  it("prefers an explicit data-lightbox-src for the full-size image", () => {
    hires.dispatchEvent(new Event("click", { bubbles: true }))

    expect(dialog().querySelector("img.m3-lightbox__img").src).toContain("/full.jpg")
  })

  it("closes and removes the dialog when the close button is clicked", () => {
    photo.dispatchEvent(new Event("click", { bubbles: true }))
    dialog().querySelector(".m3-lightbox__close").click()

    expect(dialog()).toBeNull()
  })

  it("closes when the backdrop (the dialog itself) is clicked", () => {
    photo.dispatchEvent(new Event("click", { bubbles: true }))
    const d = dialog()
    d.dispatchEvent(new Event("click", { bubbles: true })) // target === dialog

    expect(dialog()).toBeNull()
  })

  it("does not close when the image itself is clicked", () => {
    photo.dispatchEvent(new Event("click", { bubbles: true }))
    const image = dialog().querySelector("img.m3-lightbox__img")
    image.dispatchEvent(new Event("click", { bubbles: true }))

    expect(dialog()).not.toBeNull()
  })
})

describe("lightbox_controller fallbacks", () => {
  const FALLBACK_HTML = `
    <div data-controller="lightbox">
      <a id="link" href="/photos/1">
        <img id="photo" src="/photo-small.jpg" alt="A nice fish"
             data-action="click->lightbox#open" />
      </a>
      <img id="no-alt" src="/small.jpg" data-action="click->lightbox#open" />
      <img id="no-src" alt="Still uploading" data-action="click->lightbox#open" />
    </div>
  `

  beforeEach(async () => {
    await mount("lightbox", LightboxController, FALLBACK_HTML)
    HTMLDialogElement.prototype.showModal = vi.fn(function () {
      this.setAttribute("open", "")
    })
    HTMLDialogElement.prototype.close = vi.fn(function () {
      this.removeAttribute("open")
      this.dispatchEvent(new Event("close"))
    })
  })

  afterEach(teardown)

  const dialog = () => document.querySelector("dialog.m3-lightbox")
  const click = (id) => {
    const event = new Event("click", { bubbles: true, cancelable: true })
    document.getElementById(id).dispatchEvent(event)
    return event
  }

  it("cancels the click so a wrapping link does not navigate away", () => {
    const event = click("photo")

    expect(event.defaultPrevented).toBe(true)
    expect(dialog()).not.toBeNull()
    expect(HTMLDialogElement.prototype.showModal).toHaveBeenCalledTimes(1)
  })

  it("opens nothing and leaves the click alone for an image with no source", () => {
    const event = click("no-src")

    expect(dialog()).toBeNull()
    expect(event.defaultPrevented).toBe(false)
  })

  it("labels the dialog generically when the image has no alt text", () => {
    click("no-alt")

    expect(dialog().getAttribute("aria-label")).toBe("Image preview")
    expect(dialog().querySelector("img.m3-lightbox__img").getAttribute("alt")).toBe("")
    expect(dialog().querySelector(".m3-lightbox__close").getAttribute("aria-label")).toBe("Close image")
  })

  it("falls back to the open attribute where showModal is unsupported", () => {
    HTMLDialogElement.prototype.showModal = undefined

    click("photo")

    expect(dialog()).not.toBeNull()
    expect(dialog().hasAttribute("open")).toBe(true)
  })
})
