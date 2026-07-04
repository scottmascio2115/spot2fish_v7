import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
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

import BridgePushTokenController from "../../../app/javascript/controllers/bridge/push_token_controller.js"

const FIXTURE = `<div data-controller="bridge--push-token"></div>`

describe("bridge/push_token_controller", () => {
  beforeEach(() => {
    document.head.innerHTML = `<meta name="csrf-token" content="test-csrf">`
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue({ ok: true }))
  })

  afterEach(() => {
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
    document.head.innerHTML = ""
    teardown()
  })

  it("asks the shell for an APNs token on connect", async () => {
    const sendSpy = vi.spyOn(BridgePushTokenController.prototype, "send").mockImplementation(() => {})

    await mount("bridge--push-token", BridgePushTokenController, FIXTURE)

    expect(sendSpy).toHaveBeenCalledWith("register", {}, expect.any(Function))
  })

  it("registers the token the shell returns, with the CSRF header", async () => {
    vi.spyOn(BridgePushTokenController.prototype, "send").mockImplementation(
      (_event, _data, callback) => callback({ data: { token: "abc123" } })
    )

    await mount("bridge--push-token", BridgePushTokenController, FIXTURE)

    expect(fetch).toHaveBeenCalledWith("/api/v1/device_tokens", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": "test-csrf",
      },
      body: JSON.stringify({ token: "abc123" }),
    })
  })

  it("does not register anything when the shell returns no token", async () => {
    vi.spyOn(BridgePushTokenController.prototype, "send").mockImplementation(
      (_event, _data, callback) => callback({ data: { token: null } })
    )

    await mount("bridge--push-token", BridgePushTokenController, FIXTURE)

    expect(fetch).not.toHaveBeenCalled()
  })
})
