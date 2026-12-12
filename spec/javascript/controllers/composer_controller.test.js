import { describe, it, expect, afterEach, beforeEach, vi } from "vitest"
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

describe("composer_controller focus", () => {
  afterEach(teardown)

  it("puts the cursor in the post body when the composer opens", async () => {
    const { element } = await mount("composer", ComposerController, html())
    const body = element.querySelector("[data-composer-target='body']")
    expect(document.activeElement).not.toBe(body)

    element.querySelector("[data-composer-target='trigger']").dispatchEvent(new Event("click"))

    expect(document.activeElement).toBe(body)
  })

  it("does not steal focus when it merely starts expanded after a failed submit", async () => {
    const { element } = await mount("composer", ComposerController, html(true))

    expect(document.activeElement).not.toBe(element.querySelector("[data-composer-target='body']"))
  })

  it("still expands when the form has no body field to focus", async () => {
    const { element } = await mount(
      "composer",
      ComposerController,
      `<div data-controller="composer">
         <button data-composer-target="trigger" data-action="composer#open">New post</button>
         <div data-composer-target="form" hidden><input type="file"></div>
       </div>`
    )
    const trigger = element.querySelector("[data-composer-target='trigger']")

    trigger.dispatchEvent(new Event("click"))

    expect(trigger.hidden).toBe(true)
    expect(element.querySelector("[data-composer-target='form']").hidden).toBe(false)
  })
})

// A Material field that had not rendered while the form was hidden cannot take
// focus on the first try; the controller tries once more on the next frame.
describe("composer_controller focus retry", () => {
  let frames, element, body

  beforeEach(async () => {
    frames = []
    vi.stubGlobal("requestAnimationFrame", (callback) => frames.push(callback))
    ;({ element } = await mount("composer", ComposerController, html()))
    body = element.querySelector("[data-composer-target='body']")
    element.querySelector("[data-composer-target='trigger']").dispatchEvent(new Event("click"))
    body.focus = vi.fn()
  })

  afterEach(() => {
    vi.unstubAllGlobals()
    teardown()
  })

  const nextFrame = () => frames.forEach((callback) => callback())

  it("leaves a field that took focus alone", () => {
    nextFrame()
    expect(body.focus).not.toHaveBeenCalled()
  })

  it("focuses the field again when the first try did not take", () => {
    document.activeElement.blur()
    nextFrame()
    expect(body.focus).toHaveBeenCalledTimes(1)
  })

  it("does nothing when the composer was closed before the frame", () => {
    document.activeElement.blur()
    element.querySelector("[data-action='composer#close']").dispatchEvent(new Event("click"))
    nextFrame()
    expect(body.focus).not.toHaveBeenCalled()
  })

  it("does nothing when the field left the page before the frame", () => {
    body.remove()
    nextFrame()
    expect(body.focus).not.toHaveBeenCalled()
  })
})
