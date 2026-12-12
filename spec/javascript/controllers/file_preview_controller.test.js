import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import FilePreviewController from "../../../app/javascript/controllers/file_preview_controller.js"
import { mount, teardown, flush } from "../test_helper.js"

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

describe("file_preview_controller object URL lifecycle", () => {
  let controller, element, input, image, submit

  beforeEach(async () => {
    let n = 0
    URL.createObjectURL = vi.fn(() => `blob:preview-${++n}`)
    URL.revokeObjectURL = vi.fn()
    ;({ controller, element } = await mount("file-preview", FilePreviewController, HTML))
    input = element.querySelector("[data-file-preview-target='input']")
    image = element.querySelector("[data-file-preview-target='image']")
    submit = element.querySelector("[data-file-preview-target='submit']")
  })

  afterEach(teardown)

  const choose = (name) => {
    attachFile(input, new File(["x"], name, { type: "image/jpeg" }))
    input.dispatchEvent(new Event("change"))
  }

  it("does not revoke anything for the first photo, then frees the old URL when a second replaces it", () => {
    choose("first.jpg")
    expect(URL.revokeObjectURL).not.toHaveBeenCalled()

    choose("second.jpg")

    expect(URL.revokeObjectURL).toHaveBeenCalledTimes(1)
    expect(URL.revokeObjectURL).toHaveBeenCalledWith("blob:preview-1")
    expect(image.getAttribute("src")).toBe("blob:preview-2")
    expect(element.querySelector("[data-file-preview-target='name']").textContent).toBe("second.jpg")
  })

  it("frees the preview URL when the form leaves the page", async () => {
    choose("catch.jpg")

    element.remove()
    await flush()

    expect(URL.revokeObjectURL).toHaveBeenCalledWith("blob:preview-1")
  })

  it("frees the URL only once across clear and disconnect", async () => {
    choose("catch.jpg")
    controller.clear()
    element.remove()
    await flush()

    expect(URL.revokeObjectURL).toHaveBeenCalledTimes(1)
  })

  it("deselecting the file empties the caption and frees the URL", () => {
    choose("catch.jpg")
    Object.defineProperty(input, "files", { value: [], configurable: true })
    input.dispatchEvent(new Event("change"))

    expect(element.querySelector("[data-file-preview-target='name']").textContent).toBe("")
    expect(image.hasAttribute("src")).toBe(false)
    expect(URL.revokeObjectURL).toHaveBeenCalledWith("blob:preview-1")
  })

  it("leaves the button alone when a submit ends that this controller never saw start", () => {
    submit.setAttribute("disabled", "")

    element.dispatchEvent(new Event("turbo:submit-end"))

    expect(submit.hasAttribute("disabled")).toBe(true)
    expect(submit.innerHTML).toBe("Share")
  })

  it("restores the original label only once when submit-end fires twice", () => {
    element.dispatchEvent(new Event("turbo:submit-start"))
    element.dispatchEvent(new Event("turbo:submit-end"))
    submit.innerHTML = "Share again"
    element.dispatchEvent(new Event("turbo:submit-end"))

    expect(submit.innerHTML).toBe("Share again")
  })
})

// The avatar editor wires only the file input: no body, preview figure,
// caption or controller-managed submit button.
const INPUT_ONLY_HTML = `
  <form data-controller="file-preview"
        data-action="turbo:submit-start->file-preview#submitStart turbo:submit-end->file-preview#submitEnd">
    <input type="file" data-file-preview-target="input"
           data-action="change->file-preview#preview" />
    <button id="plain-submit">Save</button>
  </form>
`

describe("file_preview_controller with only a file input", () => {
  let controller, element, input

  beforeEach(async () => {
    URL.createObjectURL = vi.fn(() => "blob:preview")
    URL.revokeObjectURL = vi.fn()
    ;({ controller, element } = await mount("file-preview", FilePreviewController, INPUT_ONLY_HTML))
    input = element.querySelector("[data-file-preview-target='input']")
  })

  afterEach(teardown)

  it("still tracks the chosen photo and frees it on reset", () => {
    const file = new File(["x"], "me.jpg", { type: "image/jpeg" })
    attachFile(input, file)
    input.dispatchEvent(new Event("change"))
    expect(URL.createObjectURL).toHaveBeenCalledWith(file)

    controller.reset()

    expect(URL.revokeObjectURL).toHaveBeenCalledWith("blob:preview")
  })

  it("does not touch a submit button it was not given", () => {
    const plain = document.getElementById("plain-submit")

    element.dispatchEvent(new Event("turbo:submit-start"))
    expect(plain.hasAttribute("disabled")).toBe(false)
    expect(plain.innerHTML).toBe("Save")

    element.dispatchEvent(new Event("turbo:submit-end"))
    expect(plain.innerHTML).toBe("Save")
  })
})
