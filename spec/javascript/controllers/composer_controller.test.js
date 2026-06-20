import { describe, it, expect, afterEach, beforeEach } from "vitest"
import ComposerController from "../../../app/javascript/controllers/composer_controller.js"
import { mount, teardown } from "../test_helper.js"

const html = (expanded = false) => `
  <div data-controller="composer" data-composer-expanded-value="${expanded}">
    <button data-composer-target="trigger" data-action="composer#open">New post</button>
    <div data-composer-target="form" hidden>
      <textarea data-composer-target="body"></textarea>
      <button data-action="composer#close">Cancel</button>
    </div>
  </div>
`

describe("composer_controller", () => {
  let element, trigger, form

  const bind = async (expanded = false) => {
    ({ element } = await mount("composer", ComposerController, html(expanded)))
    trigger = element.querySelector("[data-composer-target='trigger']")
    form = element.querySelector("[data-composer-target='form']")
  }

  afterEach(teardown)

  it("starts collapsed: trigger shown, form hidden", async () => {
    await bind()
    expect(trigger.hidden).toBe(false)
    expect(form.hidden).toBe(true)
  })

  it("expands when the trigger is clicked", async () => {
    await bind()
    trigger.dispatchEvent(new Event("click"))

    expect(trigger.hidden).toBe(true)
    expect(form.hidden).toBe(false)
  })

  it("collapses again when cancel is clicked", async () => {
    await bind()
    trigger.dispatchEvent(new Event("click"))
    form.querySelector("[data-action='composer#close']").dispatchEvent(new Event("click"))

    expect(trigger.hidden).toBe(false)
    expect(form.hidden).toBe(true)
  })

  it("starts expanded when re-rendered with errors", async () => {
    await bind(true)
    expect(trigger.hidden).toBe(true)
    expect(form.hidden).toBe(false)
  })
})
