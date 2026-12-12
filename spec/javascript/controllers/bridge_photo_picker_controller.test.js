import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
import { mount, teardown } from "../test_helper.js"

// Stub the bridge package: BridgeComponent.shouldLoad checks the native app's
// user agent, and send() talks to the iOS shell — neither exists in jsdom.
vi.mock("@hotwired/hotwire-native-bridge", async () => {
  const { Controller } = await import("@hotwired/stimulus")
  return {
    BridgeComponent: class extends Controller {
      static component = ""
      send() {}
    },
  }
})

import BridgePhotoPickerController from "../../../app/javascript/controllers/bridge/photo_picker_controller.js"

// 1x1 transparent PNG.
const BASE64_PIXEL =
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="

const HTML = `
  <label data-controller="bridge--photo-picker" data-action="click->bridge--photo-picker#pick">
    Photo
    <input type="file" accept="image/*">
  </label>
`

describe("bridge/photo_picker_controller", () => {
  let element, label, input, sendSpy

  beforeEach(async () => {
    // jsdom implements neither `new DataTransfer()` nor assigning
    // `input.files`; fake both so the injection path is testable.
    vi.stubGlobal(
      "DataTransfer",
      class {
        constructor() {
          this.files = []
          this.items = { add: (file) => this.files.push(file) }
        }
      }
    )
    sendSpy = vi.spyOn(BridgePhotoPickerController.prototype, "send")
    ;({ element } = await mount("bridge--photo-picker", BridgePhotoPickerController, HTML))
    label = element
    input = element.querySelector("input[type='file']")
    Object.defineProperty(input, "files", { writable: true, value: [] })
  })

  afterEach(() => {
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    teardown()
  })

  it("asks the native shell for a photo instead of opening the OS picker", () => {
    sendSpy.mockImplementation(() => {})

    label.click()

    expect(sendSpy).toHaveBeenCalledWith("pick", {}, expect.any(Function))
  })

  it("injects the returned photo into the file input and fires change", () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { data: BASE64_PIXEL, filename: "catch.jpg", type: "image/jpeg" } })
    )
    const changed = vi.fn()
    input.addEventListener("change", changed)

    label.click()

    expect(input.files).toHaveLength(1)
    expect(input.files[0].name).toBe("catch.jpg")
    expect(input.files[0].type).toBe("image/jpeg")
    expect(changed).toHaveBeenCalled()
  })

  it("leaves the input alone when the pick is cancelled", () => {
    sendSpy.mockImplementation((event, data, callback) => callback({ data: { data: null } }))
    const changed = vi.fn()
    input.addEventListener("change", changed)

    label.click()

    expect(input.files).toHaveLength(0)
    expect(changed).not.toHaveBeenCalled()
  })
})

describe("bridge/photo_picker_controller reply edge cases", () => {
  let sendSpy, transfers

  const mountPicker = (html = HTML) => mount("bridge--photo-picker", BridgePhotoPickerController, html)

  beforeEach(() => {
    transfers = 0
    vi.stubGlobal(
      "DataTransfer",
      class {
        constructor() {
          transfers += 1
          this.files = []
          this.items = { add: (file) => this.files.push(file) }
        }
      }
    )
    sendSpy = vi.spyOn(BridgePhotoPickerController.prototype, "send")
  })

  afterEach(() => {
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    teardown()
  })

  it("uploads as photo.jpg / image/jpeg when the shell sends bytes with no metadata", async () => {
    sendSpy.mockImplementation((event, data, callback) => callback({ data: { data: BASE64_PIXEL } }))
    const { element } = await mountPicker()
    const input = element.querySelector("input[type='file']")
    Object.defineProperty(input, "files", { writable: true, value: [] })

    element.click()

    expect(input.files).toHaveLength(1)
    expect(input.files[0].name).toBe("photo.jpg")
    expect(input.files[0].type).toBe("image/jpeg")
  })

  it("keeps the shell's filename and type, and decodes base64 to the original byte count", async () => {
    sendSpy.mockImplementation((event, data, callback) =>
      callback({ data: { data: BASE64_PIXEL, filename: "pixel.png", type: "image/png" } })
    )
    const { element } = await mountPicker()
    const input = element.querySelector("input[type='file']")
    Object.defineProperty(input, "files", { writable: true, value: [] })

    element.click()

    expect(input.files[0].name).toBe("pixel.png")
    expect(input.files[0].type).toBe("image/png")
    // Raw bytes, not the (about a third longer) base64 text.
    expect(input.files[0].size).toBe(atob(BASE64_PIXEL).length)
    expect(input.files[0].size).toBeLessThan(BASE64_PIXEL.length)
  })

  it("decodes high bytes without mangling them", async () => {
    const { controller } = await mountPicker()

    expect(Array.from(controller.decode(btoa("\x89PNG\xff\x00")))).toEqual([0x89, 0x50, 0x4e, 0x47, 0xff, 0x00])
  })

  it("ignores a reply with no payload at all", async () => {
    sendSpy.mockImplementation((event, data, callback) => callback({}))
    const { element } = await mountPicker()
    const input = element.querySelector("input[type='file']")
    const changed = vi.fn()
    input.addEventListener("change", changed)

    element.click()

    expect(transfers).toBe(0)
    expect(changed).not.toHaveBeenCalled()
  })

  it("builds no file when the label wraps no file input", async () => {
    sendSpy.mockImplementation((event, data, callback) => callback({ data: { data: BASE64_PIXEL } }))
    const { element } = await mountPicker(
      `<label data-controller="bridge--photo-picker" data-action="click->bridge--photo-picker#pick">Photo</label>`
    )
    const changed = vi.fn()
    document.addEventListener("change", changed)

    element.click()
    document.removeEventListener("change", changed)

    expect(sendSpy).toHaveBeenCalledWith("pick", {}, expect.any(Function))
    expect(transfers).toBe(0)
    expect(changed).not.toHaveBeenCalled()
  })
})
