import { describe, it, expect, afterEach, vi } from "vitest"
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

import BridgeSessionController from "../../../app/javascript/controllers/bridge/session_controller.js"

describe("bridge/session_controller", () => {
  afterEach(() => {
    vi.restoreAllMocks()
    teardown()
  })

  it("reports a signed-in page to the shell on connect", async () => {
    const sendSpy = vi.spyOn(BridgeSessionController.prototype, "send").mockImplementation(() => {})

    await mount(
      "bridge--session",
      BridgeSessionController,
      `<div data-controller="bridge--session" data-bridge--session-signed-in-value="true"></div>`
    )

    expect(sendSpy).toHaveBeenCalledWith("update", { signedIn: true })
  })

  it("reports a signed-out page to the shell on connect", async () => {
    const sendSpy = vi.spyOn(BridgeSessionController.prototype, "send").mockImplementation(() => {})

    await mount(
      "bridge--session",
      BridgeSessionController,
      `<div data-controller="bridge--session" data-bridge--session-signed-in-value="false"></div>`
    )

    expect(sendSpy).toHaveBeenCalledWith("update", { signedIn: false })
  })
})
