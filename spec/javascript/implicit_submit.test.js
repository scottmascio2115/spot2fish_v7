import { describe, it, expect, beforeEach, vi } from "vitest"
import { submitOnEnter } from "../../app/javascript/material/implicit_submit.js"

// jsdom has no Material components; the handler only relies on the tag name,
// `type`, and the enclosing form, so plain elements with those stand in.
function build(fieldAttributes = "") {
  document.body.innerHTML = `
    <form>
      <md-outlined-text-field ${fieldAttributes}></md-outlined-text-field>
      <md-filled-button type="submit"></md-filled-button>
    </form>`
  const form = document.querySelector("form")
  const field = document.querySelector("md-outlined-text-field")
  const button = document.querySelector("md-filled-button")
  button.click = vi.fn()
  form.requestSubmit = vi.fn()
  return { form, field, button }
}

function press(target, init = {}) {
  const event = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true, ...init })
  target.addEventListener("keydown", submitOnEnter, { once: true })
  target.dispatchEvent(event)
  return event
}

describe("submitOnEnter", () => {
  beforeEach(() => { document.body.innerHTML = "" })

  it("submits the form through its submit control when Enter is pressed in a text field", () => {
    const { field, button } = build()

    const event = press(field)

    expect(button.click).toHaveBeenCalledTimes(1)
    expect(event.defaultPrevented).toBe(true)
  })

  it("falls back to requestSubmit when the form has no enabled submit control", () => {
    const { form, field, button } = build()
    button.disabled = true

    press(field)

    expect(button.click).not.toHaveBeenCalled()
    expect(form.requestSubmit).toHaveBeenCalledTimes(1)
  })

  it("leaves a newline in a textarea field alone", () => {
    const { field, button } = build('type="textarea"')

    const event = press(field)

    expect(button.click).not.toHaveBeenCalled()
    expect(event.defaultPrevented).toBe(false)
  })

  it("does not submit twice while the key is held down", () => {
    const { field, button } = build()

    press(field, { repeat: true })

    expect(button.click).not.toHaveBeenCalled()
  })

  it("yields to a handler that already used the key (combobox, place search)", () => {
    const { field, button } = build()
    field.addEventListener("keydown", (event) => event.preventDefault(), { once: true })

    press(field)

    expect(button.click).not.toHaveBeenCalled()
  })

  it("ignores other keys and modified Enter", () => {
    const { field, button } = build()

    press(field, { key: "a" })
    press(field, { shiftKey: true })

    expect(button.click).not.toHaveBeenCalled()
  })

  it("ignores Enter outside a Material text field", () => {
    const { button } = build()

    press(button)

    expect(button.click).not.toHaveBeenCalled()
  })

  it("leaves a text field that sits outside any form alone", () => {
    document.body.innerHTML = "<md-outlined-text-field></md-outlined-text-field>"
    const event = press(document.querySelector("md-outlined-text-field"))
    expect(event.defaultPrevented).toBe(false)
  })
})
