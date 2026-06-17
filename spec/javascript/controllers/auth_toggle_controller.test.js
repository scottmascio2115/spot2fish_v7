import { describe, it, expect, afterEach, beforeEach } from "vitest"
import AuthToggleController from "../../../app/javascript/controllers/auth_toggle_controller.js"
import { mount, teardown } from "../test_helper.js"

const HTML = `
  <div data-controller="auth-toggle" data-auth-toggle-mode-value="signup">
    <button data-action="click->auth-toggle#showLogin">Log in</button>
    <div data-auth-toggle-target="card">
      <button data-panel="signup" data-auth-toggle-target="tab" data-action="click->auth-toggle#show">Sign up</button>
      <button data-panel="login" data-auth-toggle-target="tab" data-action="click->auth-toggle#show">Log in</button>
      <div data-panel="signup" data-auth-toggle-target="panel">signup form</div>
      <div data-panel="login" data-auth-toggle-target="panel" hidden>login form</div>
    </div>
    <button data-action="click->auth-toggle#showSignup">Create account</button>
  </div>
`

describe("auth_toggle_controller", () => {
  let element

  const panel = (mode) => element.querySelector(`[data-auth-toggle-target='panel'][data-panel='${mode}']`)
  const tab = (mode) => element.querySelector(`[data-auth-toggle-target='tab'][data-panel='${mode}']`)

  beforeEach(async () => {
    // jsdom doesn't implement scrollIntoView; stub it so show* don't throw.
    Element.prototype.scrollIntoView = () => {}
    ;({ element } = await mount("auth-toggle", AuthToggleController, HTML))
  })

  afterEach(teardown)

  it("shows the signup panel by default (mode value)", () => {
    expect(panel("signup").hidden).toBe(false)
    expect(panel("login").hidden).toBe(true)
    expect(tab("signup").getAttribute("aria-selected")).toBe("true")
    expect(tab("login").getAttribute("aria-selected")).toBe("false")
  })

  it("switches to the login panel when its tab is clicked", () => {
    tab("login").click()

    expect(panel("login").hidden).toBe(false)
    expect(panel("signup").hidden).toBe(true)
    expect(tab("login").classList.contains("m3-auth-panel__tab--active")).toBe(true)
  })

  it("scrolls the card into view on connect when scroll value is set", async () => {
    teardown()
    let scrolled = false
    Element.prototype.scrollIntoView = function () {
      if (this.dataset.authToggleTarget === "card") scrolled = true
    }

    const html = HTML.replace('data-auth-toggle-mode-value="signup"', 'data-auth-toggle-mode-value="login" data-auth-toggle-scroll-value="true"')
    await mount("auth-toggle", AuthToggleController, html)

    expect(scrolled).toBe(true)
  })

  it("external showLogin / showSignup buttons switch panels", () => {
    element.querySelector("[data-action='click->auth-toggle#showLogin']").click()
    expect(panel("login").hidden).toBe(false)

    element.querySelector("[data-action='click->auth-toggle#showSignup']").click()
    expect(panel("signup").hidden).toBe(false)
    expect(panel("login").hidden).toBe(true)
  })
})
