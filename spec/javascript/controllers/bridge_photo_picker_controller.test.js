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
