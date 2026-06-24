import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import FilePreviewController from "../../../app/javascript/controllers/file_preview_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `
  <form data-controller="file-preview"
        data-action="turbo:submit-start->file-preview#submitStart turbo:submit-end->file-preview#submitEnd">
    <textarea data-file-preview-target="body">half-written</textarea>
    <input type="file" data-file-preview-target="input"
           data-action="change->file-preview#preview" />
    <figure data-file-preview-target="preview" hidden>
      <img data-file-preview-target="image" />
      <figcaption data-file-preview-target="name"></figcaption>
    </figure>
    <md-filled-button data-file-preview-target="submit">Share</md-filled-button>
  </form>
`

function attachFile(input, file) {
  Object.defineProperty(input, "files", { value: [file], configurable: true })
}

describe("file_preview_controller", () => {
  let controller, element, input, preview, image, name, body

  beforeEach(async () => {
    URL.createObjectURL = vi.fn(() => "blob:preview")
    URL.revokeObjectURL = vi.fn()
    ;({ controller, element } = await mount("file-preview", FilePreviewController, HTML))
    input = element.querySelector("[data-file-preview-target='input']")
    preview = element.querySelector("[data-file-preview-target='preview']")
    image = element.querySelector("[data-file-preview-target='image']")
    name = element.querySelector("[data-file-preview-target='name']")
    body = element.querySelector("[data-file-preview-target='body']")
  })

  afterEach(teardown)

  it("shows a thumbnail + filename when a photo is chosen", () => {
    const file = new File(["x"], "catch.jpg", { type: "image/jpeg" })
    attachFile(input, file)
    input.dispatchEvent(new Event("change"))

    expect(URL.createObjectURL).toHaveBeenCalledWith(file)
    expect(image.getAttribute("src")).toBe("blob:preview")
    expect(name.textContent).toBe("catch.jpg")
    expect(preview.hidden).toBe(false)
  })

  it("clears the preview when no file is selected", () => {
    attachFile(input, null)
    Object.defineProperty(input, "files", { value: [], configurable: true })
    controller.preview()

    expect(preview.hidden).toBe(true)
    expect(image.hasAttribute("src")).toBe(false)
  })

  it("reset() abandons the post: clears body, input, and preview", () => {
    const file = new File(["x"], "catch.jpg", { type: "image/jpeg" })
    attachFile(input, file)
    input.dispatchEvent(new Event("change"))

    controller.reset()

    expect(body.value).toBe("")
    expect(preview.hidden).toBe(true)
    expect(URL.revokeObjectURL).toHaveBeenCalled()
  })

  it("shows a spinner and disables the submit button while uploading", () => {
    const submit = element.querySelector("[data-file-preview-target='submit']")

    element.dispatchEvent(new Event("turbo:submit-start"))

    expect(submit.hasAttribute("disabled")).toBe(true)
    expect(submit.querySelector("md-circular-progress")).not.toBeNull()
    expect(submit.textContent).toContain("Saving…")
  })

  it("restores the submit button when submission ends (e.g. validation error)", () => {
    const submit = element.querySelector("[data-file-preview-target='submit']")

    element.dispatchEvent(new Event("turbo:submit-start"))
    element.dispatchEvent(new Event("turbo:submit-end"))

    expect(submit.hasAttribute("disabled")).toBe(false)
    expect(submit.querySelector("md-circular-progress")).toBeNull()
    expect(submit.textContent).toBe("Share")
  })
})
